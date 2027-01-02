# The inventory screen: the game's character panel (the paper doll's slots, the hero's numbers,
# the bag's tabs and cells, the gold) drawn from its own layout record, filled from
# viewer/inventory.gd, with the item tooltips of viewer/items.gd.
#
#   const UiInventory = preload("res://viewer/ui_inventory.gd")
#   var screen := UiInventory.new()
#   add_child(screen)
#   screen.setup(storage, ui, items, inventory, {"name": "...", "female": false})
#   screen.toggle()           # or open() / close(); it also listens for its own key (controls.gd)
#
# Signals: opened, closed, dropped(instance) (an item let go outside the panel: the caller puts
# it on the ground), used(instance) (a consumable used from the bag).
#
# What is the game's and what is ours:
#   The layout is the dialog InventoryGrid (group 46, 157080), its template
#   Template_CharacterPanel, built by ui_dialog.gd: positions, sizes, pictures, fonts, texts.
#   The dialog Inventory (4007) only instances this template three times (the player's panel at
#   the right, a container, a second player at the left); the right one is drawn here.
#   The game's code fills the panel at run time; that part is ours, each rule at its place below:
#   which controls are on for a class and a tab, the cells of the bag, the items' pictures, the
#   numbers, the tooltip's box, the mouse and the keys.
#   The panel's frame, its tabs and their plates are templates and styles of other dialogs
#   (StyleWindows 207620, StyleButtons 3944); ui_dialog.gd does not follow those, so this file
#   builds them (_instance_foreign, _apply_parent_styles).
#   The hero's model: the panel has no control for it. The game draws a world of its own under
#   the panel (PlayerClassDefinition.snoInventoryUIWorld, e.g. PaperDoll_Barbarian 315707: one
#   scene and the weather weather_paperDoll_<class>) and the panel shows it through its middle,
#   over the picture ClassBackground, which is also what a drag turns the model by (its onDrag).
#   Here (set_model): a copy of the hero's own model in a view over ClassBackground, turned by a
#   drag. That world is read on the game's worker the first time the panel opens (_doll_room); until
#   it stands, and where there is none, the model has a view of our own light.
#   The strip of main pages over the panel (the page's name and key, a tab per page) is
#   ui_main_tabs.gd; the pages other than this panel (abilities, the class's, activities) are
#   ui_panel_page.gd, built when their tab is first chosen (_build_page, show_main).
#   NOT DRAWN: the button legend (dialog ButtonLegend 162972), the materials' fly-out
#   (MaterialsButton opens the statistics' alone: ui_hero_numbers.gd), the inspect and wardrobe
#   buttons' screens (shown, no action), the talisman's, the mount's and the seasonal pages.
extends Control

signal opened
signal closed
signal dropped(instance: Dictionary)
signal used(instance: Dictionary)

const UiDialog = preload("res://viewer/ui_dialog.gd")
const GameText = preload("res://viewer/game_text.gd")
const Controls = preload("res://viewer/controls.gd")
const Rules = preload("res://viewer/rules.gd")       # our own rules: the DevTools screen "Reguły własne"
const Runes = preload("res://viewer/runes.gd")
const ItemPlate = preload("res://viewer/ui_item_plate.gd")
const UiMainTabs = preload("res://viewer/ui_main_tabs.gd")     # the strip of main pages over the panel
const UiPanelPage = preload("res://viewer/ui_panel_page.gd")   # the pages other than the character's

const DIALOG := 157080                       # InventoryGrid
const PANEL_TEMPLATE := "Template_CharacterPanel"
const PANEL_NAME := "CharacterPanel"
# Ours: the panel's width. The template's root has no nWidth (its parent style 3622749923 is
# another dialog's and is not followed); its content, Inventory_Content_All, has nWidth 780.
const PANEL_WIDTH := 780.0

# The class's slot (inventory.gd BODY_SLOTS) -> its control in the paper doll. The controls'
# names are the record's. HYPOTHESIS where a name does not say it: which finger is ring1 (body
# slot 19), that the main hand is armLeft and oneHandRight, the off hand armRight and oneHandLeft
# (the game shows the main weapon at the lower left of the doll).
const SLOT_CONTROLS := {
	"helm": "inventory_button_head", "chest": "inventory_button_torso",
	"gloves": "inventory_button_hands", "legs": "inventory_button_legs",
	"boots": "inventory_button_feet", "amulet": "inventory_button_neck",
	"ring1": "inventory_button_fingerRight", "ring2": "inventory_button_fingerLeft",
	"main_hand": "inventory_button_armLeft", "off_hand": "inventory_button_armRight",
	"two_hand_blunt": "inventory_button_twoHandBludgeoning",
	"two_hand_slash": "inventory_button_twoHandSlicing",
	"one_hand_main": "inventory_button_oneHandRight",
	"one_hand_off": "inventory_button_oneHandLeft",
}
# The rogue's arsenal has its own controls (paperdoll_arsenal_rogue; the ranged weapon's button
# is named inventory_button_twoHandBludgeoning_rogue under paperdoll_twoHandRanged_rogue).
const SLOT_CONTROLS_RANGED := {
	"two_hand_ranged": "inventory_button_twoHandBludgeoning_rogue",
	"one_hand_main": "inventory_button_oneHandRight_rogue",
	"one_hand_off": "inventory_button_oneHandLeft_rogue",
}
# The weapon groups of the doll; the record has paperdoll_arsenal on and the rogue's off, and the
# game's code picks by class. Ours: by the class's slots (inventory.gd _read_class).
const GROUP_ARMS := ["paperdoll_armLeft", "paperdoll_armRight"]
const GROUP_ARSENAL := "paperdoll_arsenal"
const GROUP_ARSENAL_RANGED := "paperdoll_arsenal_rogue"

# The bag's tab (ItemTypeDefinition.ePackSlot, inventory.gd TAB_*) -> its window and the control
# its cells are in (the record's names; the cells' container has the style Style_BagGridContainer).
const BAG_WINDOWS := {0: "bag_gear", 1: "bag_socketables", 2: "bag_consumables", 3: "bag_questItems", 4: "bag_dungeonkeys", 5: "bag_talisman"}
const BAG_GRIDS := {0: "inventory_button_backpack", 1: "inventory_button_socketables", 2: "inventory_button_consumables", 3: "inventory_button_questItems", 4: "inventory_button_dungeonkeys", 5: "inventory_button_talisman"}
# The tabs' buttons are the RadioButtons of Inventory_tabstack; each one's tab is its
# nRadioButtonValue (tab_gear none = 0, tab_socketables 1, tab_consumables 2, tab_questItems 3,
# tab_seasonal 100). The value is the bag's ePackSlot (see TAB_STACK below).
# The tabs drawn are Inventory_Icon_Tabs: an instance of the template Secondary_Tabs of the dialog
# StyleWindows (207620), whose Tabs_Stack holds Tab_1..Tab_7 (instances of
# Secondary_IconTab_Template). The panel's overrides give each its picture and its
# nRadioButtonValue: Tab_2 0 (gear), Tab_6 1 (socketables), Tab_7 5 (talisman), Tab_3 2
# (consumables), Tab_4 3 (quest items), Tab_5 4 (dungeon keys, bActive 0), Tab_1 6 (bActive 0).
# The values are the bags' ePackSlot (the talisman's 5 = Charm's and HoradricSeal's ePackSlot).
# Inventory_tabstack (tab_gear, ...) is an older row the record has off (bActive 0).
const TAB_STACK := "Tabs_Stack"
const TAB_HOST := "Inventory_Icon_Tabs"
const TAB_NAME := "Tab_Name"
# The dialogs whose templates the panel instances and we build (the frame, the tabs, the divider).
const FOREIGN_TEMPLATES := [207620]          # StyleWindows
const STACK_TYPES := ["StackPanel", "WrapPanel"]
const STACK_MARGINS := "unk_f89660f"          # see _drop_stack_offsets
const MODEL_HOST := "ClassBackground"         # the picture behind the hero's model, the drag's target
const TAB_TEMPLATE := "Secondary_IconTab_Template"   # of StyleWindows: a tab of the strip
# Ours: tabs of the strip not offered though the record has them on. The talisman's (Tab_7,
# nRadioButtonValue 5) opens a page of its own over the doll (TalismanContentContainer: charms,
# seals, their fly-out), which is not drawn, and nothing in the played part gives a talisman.
static var TABS_NOT_OFFERED: Array = [] if Rules.flag("inventory.talisman_tab", false) else [5]
const SORT_BUTTONS := {"sort_inventory": 0, "sort_socketables": 1, "sort_consumables": 2, "sort_questItems": 3, "sort_dungeonkeys": 4}
const SORT_CURRENT := "Sort_Tab_Button"
# The grid's own numbers, used when the layout gives the container no size: Style_BagGridContainer
# is 30 off each side of the 780 wide panel, and bag_gear's container has nHeight 270.
const GRID_SIZE := Vector2(720, 270)
# The gap between two cells across: the cell template inventory_item's unk_3dc9f06 = 6
# (HYPOTHESIS for the field's meaning: 11 cells of 60 and ten gaps of 6 are the container's 720).
const CELL_GAP := 6.0
# The cell's highlight: inventory_item's snoControllerHighlightTiledStyle (SelectionRectangleInset).
const HIGHLIGHT_STYLE := 585031
const TOOLTIP_STYLE := 478952                # the tiled style DefaultTooltip (the panel's "flyout" uses it)
const CLASS_NAMES := 4118                    # the string list with "PlayerClass<Class>"
const FONT := 1300                           # SansSerif, the font of the panel's texts

# Controls the record has on that we have nothing for (ours): the other currencies, the pages
# and buttons listed as not drawn above, the pad's tab arrows, the quest bag's filler picture.
const HIDDEN := [
	"Inventory_Currency_Gambling", "Inventory_Currency_PvP", "Inventory_Currency_Event",
	"Inventory_Currency_PaleMark", "Inventory_Currency_CitadelCoins", "Inventory_Currency_Seasonal",
	"Inventory_Currency_Favor", "Inventory_Currency_WarPlans", "Inventory_Currency_ArtificersStone",
	"Inventory_Currency_HoradricResin", "SeasonalContentContainer", "TalismanContentContainer",
	"PanelLegend",
	"TabLeft", "TabRight", "questItems_filler", "Item_Notifications_Stack",
]
# Controls the record has off (bActive 0) that we turn on (ours): the frame's close button,
# which the dialog Inventory (4007) turns on for its right-hand instance of this panel.
const SHOWN := ["ClosePanel"]
const CLOSE_BUTTON := "ClosePanel"
const MAIN_SCREEN := "Inventory"             # the main tab's name of this panel (ui_main_tabs.gd)

# Ours: the keys. The game keeps its bindings in the player's settings, not in these records
# (hud.gd says the same of its prompts); the panel's own hotkeys (Hotkey_closePanel: eHotkey 136)
# name actions whose keys are not in the record. As played: I and C open it, Escape closes it,
# the pad's Start opens it.
static var CLOSE_KEY: int = OS.find_keycode_from_string(Rules.text("inventory.close_key", "Escape"))
# Ours: the tooltip's box (the game's own is the dialogs ToolTip 4046 / ItemTooltipTemplate 49777,
# not read yet): width, text sizes, margins, in design pixels.
static var TIP_WIDTH: float = Rules.num("inventory.tip_width", 440.0)
static var TIP_NAME_SIZE: int = Rules.whole("inventory.tip_name_size", 26)
static var TIP_TEXT_SIZE: int = Rules.whole("inventory.tip_text_size", 20)
static var TIP_MARGIN: int = Rules.whole("inventory.tip_margin", 18)
# The colour of an item's name by quality (items.gd QUALITY_*): the game's named text colours
# (GlobalUIData.arFontColorsExt by the hash of the name). HYPOTHESIS: these are the names; the
# colour after them is ours, used when none of the names is in the table.
static var QUALITY_COLORS: Array = [
	[["c_white", "c_common"], _rule_color("inventory.quality_color_common", "d9d4c7")],
	[["c_magic", "c_blue"], _rule_color("inventory.quality_color_magic", "6b8cf2")],
	[["c_rare", "c_yellow"], _rule_color("inventory.quality_color_rare", "f2d959")],
	[["c_legendary", "c_orange"], _rule_color("inventory.quality_color_legendary", "f28c33")],
	[["c_unique", "c_gold"], _rule_color("inventory.quality_color_unique", "cca86b")],
	[["c_mythic", "c_purple"], _rule_color("inventory.quality_color_mythic", "b873e6")],
	[["c_set", "c_green"], _rule_color("inventory.quality_color_set", "4dd959")],
]
# Ours: how a kind of tooltip line is tinted when its markup has no colour of its own.
static var LINE_COLORS: Dictionary = {"type": _rule_color("inventory.tip_color_type", "b3a899"), "flavor": _rule_color("inventory.tip_color_flavor", "9e8566"),
	"requirement": _rule_color("inventory.tip_color_requirement", "b3a899"), "value": _rule_color("inventory.tip_color_value", "b3a899")}
static var COMPARE_WORN: bool = Rules.flag("inventory.compare_worn", true)
static var COMPARE_BETTER: Color = _rule_color("inventory.compare_color_better", "4dd959")
static var COMPARE_WORSE: Color = _rule_color("inventory.compare_color_worse", "e04a3a")
const TEXT_TOOLTIPS := 4280                  # string list UIToolTips (as items.gd)
const SOCKET_PLAIN := 376327111              # frames of the texture 3042 (_socket_marks)
const SOCKET_RUNE := 1031070640
const COMPARE_LABELS := ["Equipped", "ComparisonDamage", "ComparisonDamageReduction", "QuickSocket", "Jeweler_Unsocket", "SocketSwap", "RuneInactive"]
static var TIP_COLOR: Color = _rule_color("inventory.tip_color_text", "dbd1bd")
# Ours: the dark ground under the panel (how much of the world it hides), the wash and the rim
# of a quality's colour behind an item's picture, how dim a tab not chosen is when the record
# gives it no chosen picture, the count's size on a cell and its rim, the thousands' separator.
static var BACKING_ALPHA: float = Rules.num("inventory.backing_alpha", 0.94)
static var QUALITY_WASH: float = Rules.num("inventory.quality_wash", 0.16)
static var QUALITY_RIM: float = Rules.num("inventory.quality_rim", 0.55)
static var TAB_DIM: float = Rules.num("inventory.tab_dim", 0.6)
static var COUNT_SIZE: int = Rules.whole("inventory.count_size", 18)
static var COUNT_RIM: int = Rules.whole("inventory.count_rim", 4)
static var THOUSANDS: String = Rules.text("inventory.thousands_separator", "\u00a0")


# A colour kept as a rule: its hex text ("rrggbb").
static func _rule_color(name: String, default: String) -> Color:
	return Color.html(Rules.text(name, default))


var storage
var ui                                       # SwUi with its frames built
var items                                    # viewer/items.gd
var inventory                                # viewer/inventory.gd
var hero := {}                               # name, title, female
var stats := {}                              # attack, armor, hitpoints, strength, ... (set_stats)
var tab := 0
var listen := true                           # toggles on its own keys

var dlg: UiDialog
var root: Control
var panel: Control
var _backing: ColorRect
var _slot_cells := {}                        # slot -> ItemCell
var _bag_cells := {}                         # tab -> Array of ItemCell
var _tab_buttons := {}                       # tab -> Button
var _icons := {}                             # item sno -> Texture2D
var _tip: PanelContainer
var _tip_box: VBoxContainer
var _tip_worn: PanelContainer = null      # the worn thing a hovered one is shown against
var _tip_worn_box: VBoxContainer = null
var _compare_texts := {}
var _tip_lines := {}                         # instance -> its tooltip lines (read ahead in refresh)
var _tip_colors := {}                        # the game's named text colours (read once)
var _hover: Control = null
var _highlight: StyleBox
var _dialogs := {}                           # dialog SNO -> UiDialog holding that dialog's record
var _styles := {}                            # dialog SNO -> {style name hash: style}
var _tab_marks := {}                         # tab -> the picture shown on the chosen tab
var _tab_names := {}                         # tab -> its name (the tab's hTooltipText)
var _model_source = null                     # WeakRef of the model the caller gave (set_model)
var _model_view: SubViewportContainer
var _model_port: SubViewport
var _model_pivot: Node3D
var _model_camera: Camera3D
var _model_turn := 0.0                       # radians the drag has turned the model by
var main_tabs: UiMainTabs = null             # the strip of main pages (null: the record gave none)
var main_screen := MAIN_SCREEN               # the main page shown
var _pages := {}                             # screen -> UiPanelPage (the pages other than this panel, once built)
var _slot_shapes := {}                       # slot -> the TextureRect of its empty shape
var _grid_lines := {}                        # bag tab -> its GridLines
var _line_h: Texture2D = null
var _line_v: Texture2D = null
## The hero's learned skills (viewer/skills.gd), given by set_skills(): the Abilities page
## spends and gives back skill points through it.
var skills = null
## The hero's paragon boards (viewer/paragon.gd: to_save() and from_save() for who keeps the hero).
var paragon = UiPanelPage.Paragon.new()
var _no_title := ""                          # the game's text for a hero without a title
var _building := {}                          # screen -> true while its page is being built
var _failed := {}                            # screen -> true: its dialog could not be built


# One slot of the doll or one cell of the bag: shows its item's picture and count, and takes
# the mouse. `slot` is a worn slot, or `tab` and `index` a cell.
# The lines of the bag's grid. The record gives the grid no cells (the game's grid control draws
# them); its lines are, by their look and name, the strips of the texture 2DUI_InventoryBagTiles
# (444134): 252 x 6 across and 6 x 248 down. INFERENCE: no control of the dialog names them.
# Ours: a strip stretched along every boundary between two cells and round the grid, at the
# rule's width; without the pictures, lines of the rule's colour.
class GridLines extends Control:
	var across: Texture2D
	var down: Texture2D
	var color := Color(0.3, 0.28, 0.25, 0.8)
	var width := 3.0
	var cols := 1
	var rows := 1
	var step := Vector2.ZERO

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if step.x <= 0.0 or step.y <= 0.0:
			return
		for r in rows + 1:
			var y := minf(r * step.y, size.y) - width / 2.0
			var rect := Rect2(0.0, y, size.x, width)
			if across != null:
				draw_texture_rect(across, rect, false)
			else:
				draw_rect(rect, color)
		for c in cols + 1:
			var x := minf(c * step.x, size.x) - width / 2.0
			var rect := Rect2(x, 0.0, width, size.y)
			if down != null:
				draw_texture_rect(down, rect, false)
			else:
				draw_rect(rect, color)


class ItemCell extends Control:
	var screen
	var slot := ""
	var tab := -1
	var index := -1
	var back: Panel
	var icon: TextureRect
	var marks: Control
	var sockets: Array = []                  # the thing's sockets: [[frame, picture or null]]
	var count: Label
	var over: Panel

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		back = Panel.new()
		icon = TextureRect.new()
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		marks = Control.new()
		marks.draw.connect(_draw_sockets)
		count = Label.new()
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		count.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		over = Panel.new()
		over.visible = false
		for c in [back, icon, marks, count, over]:
			(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
			(c as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			add_child(c)
		back.visible = false

	# The sockets one under another in the cell's middle. OURS: the place and the size (rule
	# inventory.socket_size, the part of the cell's width); the pictures are the game's (_socket_marks).
	func _socket_rect(i: int) -> Rect2:
		var side := minf(size.x * Rules.num("inventory.socket_size", 0.48), size.y / maxf(1.0, sockets.size()))
		return Rect2((size.x - side) / 2.0, (size.y - side * sockets.size()) / 2.0 + side * i, side, side)

	func _draw_sockets() -> void:
		for i in sockets.size():
			var r := _socket_rect(i)
			if sockets[i][0] != null:
				marks.draw_texture_rect(sockets[i][0], r, false)
			if sockets[i][1] != null:
				marks.draw_texture_rect(sockets[i][1], r.grow(-r.size.x * 0.17), false)   # OURS: inside the ring

	func socket_at(at: Vector2) -> int:
		for i in sockets.size():
			if _socket_rect(i).has_point(at):
				return i
		return -1

	func _notification(what: int) -> void:
		if screen == null:
			return
		if what == NOTIFICATION_MOUSE_ENTER:
			screen._hovered(self)
		elif what == NOTIFICATION_MOUSE_EXIT:
			screen._unhovered(self)

	func _gui_input(e: InputEvent) -> void:
		if screen != null and e is InputEventMouseButton and e.pressed:
			if e.button_index == MOUSE_BUTTON_RIGHT and e.ctrl_pressed:
				screen._take_gem(self, socket_at(e.position))
				accept_event()
			elif e.button_index == MOUSE_BUTTON_RIGHT or (e.button_index == MOUSE_BUTTON_LEFT and e.double_click):
				screen._act(self)
				accept_event()

	func _get_drag_data(_at: Vector2) -> Variant:
		if screen == null or screen.instance_of(self).is_empty():
			return null
		var p := TextureRect.new()
		p.texture = icon.texture
		p.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		p.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		p.size = get_global_rect().size
		p.modulate.a = 0.85
		set_drag_preview(p)
		screen._unhovered(self)
		return {"inventory_cell": self}

	func _can_drop_data(at: Vector2, data: Variant) -> bool:
		return screen != null and data is Dictionary and data.has("inventory_cell") and screen._can_put(data.inventory_cell, self, socket_at(at))

	func _drop_data(at: Vector2, data: Variant) -> void:
		if screen != null and data is Dictionary and data.has("inventory_cell"):
			screen._put(data.inventory_cell, self, socket_at(at))


func setup(p_storage, p_ui, p_items, p_inventory, p_hero := {}) -> bool:
	add_to_group(SIDE_WINDOWS)
	var setup_from := Time.get_ticks_msec()
	storage = p_storage
	ui = p_ui
	items = p_items
	inventory = p_inventory
	hero = p_hero
	# the whole screen takes a dropped item (an item let go outside the panel), nothing else
	mouse_filter = Control.MOUSE_FILTER_PASS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	dlg = UiDialog.new(storage, ui)
	dlg.for_list = true                      # its sheets of pictures are read ahead next run (ui_dialog.gd)
	dlg.templates_by_hash = true             # the slots, the numbers and the tabs are template instances
	dlg.patch[PANEL_NAME] = {"nWidth": PANEL_WIDTH}
	dlg.on_click = _clicked
	root = dlg.build(DIALOG)
	if dlg.dialog.is_empty():
		return false
	# the build's steps timed, for what could be read before the world stands
	var steps: Array = ["record and its controls %d" % (Time.get_ticks_msec() - setup_from)]
	var step_from := Time.get_ticks_msec()
	if dlg.main != null:
		dlg.main.visible = false             # InventoryGrid_main: an empty window the record has off
	panel = dlg.instance_template(PANEL_TEMPLATE, PANEL_NAME)
	if panel == null:
		return false
	steps.append("panel template %d" % (Time.get_ticks_msec() - step_from))
	UiDialog.prof_report("character panel: its record and template")
	# Ours: a dark ground under the panel (its plates, PanelStyle_Content's HellGothicChill and
	# the frame PanelFrame, may not cover all of it), which also keeps clicks from the world.
	_backing = ColorRect.new()
	_backing.color = Color(0.05, 0.045, 0.04, BACKING_ALPHA)
	_backing.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_backing)
	root.add_child(panel)
	add_child(root)
	_highlight = dlg.tiled_stylebox(HIGHLIGHT_STYLE)
	if _highlight == null:
		var flat := StyleBoxFlat.new()       # ours, when the game's highlight is not an NSlice
		flat.draw_center = false
		flat.border_color = Color(0.95, 0.85, 0.6)
		flat.set_border_width_all(2)
		_highlight = flat
	for step in [["other dialogs' templates", _instance_foreign], ["parent styles", _apply_parent_styles], ["states", _apply_states],
			["cells", _make_cells], ["tooltip", _make_tip], ["item plate", func(): ItemPlate.warm(dlg)]]:
		step_from = Time.get_ticks_msec()
		(step[1] as Callable).call()
		UiDialog.prof_report("character panel: %s" % step[0])
		steps.append("%s %d" % [step[0], Time.get_ticks_msec() - step_from])
	print("inventory: the character's panel built in %d ms (%s)" % [Time.get_ticks_msec() - setup_from, ", ".join(steps)])
	_make_main_tabs()
	inventory.changed.connect(refresh)
	resized.connect(_layout)
	show_tab(tab)
	return true


# ---- the main pages ----

# The strip over the panel (ui_main_tabs.gd), built here, where records may be read. A page of
# a tab other than the character's (ui_panel_page.gd) takes seconds to build, so it is built
# when its tab is first chosen, on the game's worker (_build_page).
func _make_main_tabs() -> void:
	var t0 := Time.get_ticks_msec()
	main_tabs = UiMainTabs.new()
	if not main_tabs.setup(storage, ui, int(inventory.class_sno)):
		main_tabs.free()
		main_tabs = null
		return
	var t1 := Time.get_ticks_msec()
	UiDialog.prof_report("main tabs: setup")
	root.add_child(main_tabs)
	main_tabs.chosen.connect(show_main)
	main_tabs.select(MAIN_SCREEN)
	var t2 := Time.get_ticks_msec()
	_hero_buttons()
	UiDialog.prof_report("main tabs: shown and the hero's buttons")
	print("inventory: the strip of main pages built in %d ms (setup %d, added and the first page chosen %d, the hero's buttons %d); %d tiled boxes cut on the main thread so far" % [Time.get_ticks_msec() - t0, t1 - t0, t2 - t1, Time.get_ticks_msec() - t2, UiDialog.prof_made_here])


# The buttons under the hero's name, as the dialog's record has them: the pictures of the
# profile and wardrobe buttons (tIcon, which the native reader does not hand over: read from the
# record through the strip's kit), and a text that wraps where its record says so (bWordWrap:
# MaterialsButton's two lines in its 210 wide plate). Also the text of a hero without a title.
const GRID_LINE_ACROSS := 2494246943         # 2DUI_InventoryBagTiles (444134), frame 0: 252 x 6
const GRID_LINE_DOWN := 3801512021           # the same texture, frame 3: 6 x 248
static var GRID_LINE_WIDTH: float = Rules.num("inventory.grid_line_width", 3.0)
static var GRID_LINE_COLOR: Color = Color.html(Rules.text("inventory.grid_line_color", "4d4740cc"))
# The shape an empty slot shows: a frame of the texture 2DUI_PaperDoll_EmptySlotIcons (1449763:
# thirty shapes, the dim 56 x 78 ones for the doll's slots). No record read pairs a shape with a
# slot (not the dialog, not the item types); OURS, by what each picture shows:
# helm, chest, gloves, legs, boots, amulet, ring, and the sword for the main
# hand. The other weapon slots have none. "slot=handle" apart by commas.
# The frames' names, found from their handles (a handle is its name's hash, h = h * 33 + letter,
# after a beginning the ten share): Head 2097253991, Torso 504514508, Hands 489775491, Legs
# 2097397952, Feet 2097182265, Neck 2097469686, Ring 2097618149, MH 743389578, OH 743389644,
# Relic 501776420. So the pairs below are by the frames' names; which slot takes which stays
# in the game's program, and the other twenty frames' names were not found.
static var SLOT_SHAPES: Dictionary = _pairs(Rules.text("inventory.slot_shapes",
	"helm=2097253991,chest=504514508,gloves=489775491,legs=2097397952,boots=2097182265,amulet=2097469686,ring1=2097618149,ring2=2097618149,main_hand=743389578,off_hand=743389644"))
# Ours: the shape's room in its slot, as a share of the slot kept free at each side.
static var SLOT_SHAPE_INSET: float = Rules.num("inventory.slot_shape_inset", 0.15)
static func _pairs(text: String) -> Dictionary:
	var out := {}
	for part in text.split(",", false):
		var kv := part.split("=")
		if kv.size() == 2 and kv[1].strip_edges().is_valid_int():
			out[kv[0].strip_edges()] = int(kv[1].strip_edges())
	return out
const NO_TITLE := [726588, "TitleNone"]      # string list PlayerProfile
const PICTURE_BUTTONS := ["PlayerProfile_Button", "Wardrobe_Icon_Button"]
func _hero_buttons() -> void:
	_no_title = String(storage.text(NO_TITLE[0], NO_TITLE[1]))
	for n in panel.find_children("*", "Button", true, false):
		if not n.has_meta("ui_style"):
			continue
		var b := n as Button
		var num: Dictionary = (b.get_meta("ui_style") as Dictionary).get("num", {})
		if int(num.get("bWordWrap", 0)) != 0 and b.text != "":
			# The lines are broken here, between words, at the button's own width less the
			# record's text padding (flTextPaddingL / R), and the button's own wrapping is left
			# off: a wrapping button is as tall as its text at the width it has that moment, and
			# one laid out before it had its width stood 600 high over the numbers below (seen
			# with the stash open). MaterialsButton: 210 wide, "Współczynniki i" / "materiały".
			b.autowrap_mode = TextServer.AUTOWRAP_OFF
			b.alignment = HORIZONTAL_ALIGNMENT_CENTER
			b.clip_text = false
			# the plate's edges ask for no room beside the text (as the tabs' do): with them the button
			# was some 240 wide where the record says 210 (nWidth, nMaxWidth)
			for state in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
				if b.has_theme_stylebox_override(state):
					var plate: StyleBox = b.get_theme_stylebox(state).duplicate()
					plate.set_content_margin_all(0.0)
					b.add_theme_stylebox_override(state, plate)
			var room := float(num.get("nWidth", 0)) - float(num.get("flTextPaddingL", 0)) - float(num.get("flTextPaddingR", 0))
			var font := b.get_theme_font("font")
			var font_size := b.get_theme_font_size("font_size")
			if room > 0.0 and font != null:
				var lines: Array = []
				var line := ""
				for word in b.text.replace("\n", " ").split(" ", false):
					var longer := word if line == "" else line + " " + word
					if line != "" and font.get_string_size(longer, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > room:
						lines.append(line)
						line = word
					else:
						line = longer
				if line != "":
					lines.append(line)
				b.text = "\n".join(lines)
	if main_tabs == null or main_tabs.kit == null:
		return
	for name in PICTURE_BUTTONS:
		var b := _node(name) as Button
		if b == null or b.get_node_or_null(UiMainTabs.PanelKit.ICON_NAME) != null:
			continue
		b.text = ""
		main_tabs.kit.add_icon(b, main_tabs.kit.raw_fields(PANEL_TEMPLATE, name, DIALOG))
		var icon := b.get_node_or_null(UiMainTabs.PanelKit.ICON_NAME) as Control
		if icon != null:
			b.move_child(icon, 0)             # under the button's own marks (its pip)
	# the close button's cross: StyleWindows' PanelTemplate_Framing holds the button
	var x := _node(CLOSE_BUTTON) as Button
	if x != null and x.get_node_or_null(UiMainTabs.PanelKit.ICON_NAME) == null:
		main_tabs.kit.add_icon(x, main_tabs.kit.raw_fields(UiPanelPage.FRAMING_TEMPLATE, CLOSE_BUTTON, UiPanelPage.STYLE_WINDOWS))


# ---- the panel's own records read ahead ----

# On the game's worker, while the world loads (prologue.gd, with the quest's plan): the records
# of the dialogs the character's panel and the strip of main pages are built from, other than
# the panel's own, which is small (StyleWindows and StyleButtons for the templates and parent
# styles, MainInGameMenu for the strip; some 0.3 s each). setup() then finds them kept. With a
# reader of its own: the play's one is made later, with the bar. Returns how many are kept.
const STYLE_BUTTONS := 3944
static var READ_RECORDS_LOG := ""             # what read_records read, for the log (written on the worker, printed later)
static func read_records(p_storage) -> int:
	var reader = ClassDB.instantiate("SwUi")
	if reader == null or p_storage == null:
		return 0
	var kept := 0
	var from := Time.get_ticks_msec()
	var wanted: Array = FOREIGN_TEMPLATES + [STYLE_BUTTONS, UiMainTabs.DIALOG]
	# and the dialogs the panel's own record names (its templates' and its parent styles' own:
	# their records' first read was 0.4 s of the panel's build on the main thread). The panel's
	# record is read here for those names alone; the panel takes its own from UiDialog.
	var had_own: bool = UiPanelPage.PanelKit.RECORDS.has(DIALOG)
	for named in UiPanelPage.PanelKit.read_ahead(p_storage, reader, DIALOG):
		if not wanted.has(int(named)):
			wanted.append(int(named))
	if not had_own:
		UiPanelPage.PanelKit.RECORDS.erase(DIALOG)
	READ_RECORDS_LOG = "%d dialogs' records" % wanted.size()
	for id in wanted:
		UiPanelPage.PanelKit.read_ahead(p_storage, reader, int(id))
		kept += 1 if UiPanelPage.PanelKit.RECORDS.has(int(id)) else 0
		if UiPanelPage.PanelKit.RECORDS.has(int(id)) and not STYLES.has(int(id)):
			STYLES[int(id)] = _styles_table(UiPanelPage.PanelKit.RECORDS[int(id)])
	READ_RECORDS_LOG += ", %d ms on the worker" % (Time.get_ticks_msec() - from)
	return kept


# ---- the pages' records read ahead ----

# OURS. A page's first build reads the records of the dialogs its templates and parent styles
# come from (0.3 to 0.7 s each; the Abilities page nine of them, over four of its eleven
# seconds). From the panel's first opening on they are read one a job on the game's worker,
# with a pause between the jobs so that other work gets its turn: first the pages' own dialogs,
# then the dialogs those name, up to the rule's count. A page chosen later finds them kept
# (PanelKit.RECORDS). Nothing is built ahead: a page's build is one long job.
static var READ_AHEAD: bool = Rules.flag("inventory.read_ahead", true)
static var READ_AHEAD_LIMIT: int = Rules.whole("inventory.read_ahead_limit", 24)
static var READ_AHEAD_GAP: float = Rules.num("inventory.read_ahead_gap", 0.25)
var _ahead_started := false
var _ahead_queue: Array = []                 # what is still to read: the screens' names (an Array) first, then dialog ids
var _ahead_seen := {}

func _read_ahead() -> void:
	if not READ_AHEAD or _ahead_started or main_tabs == null or not _worker().is_valid():
		return
	_ahead_started = true
	var screens: Array = []
	for t in main_tabs.tabs:
		if String(t.screen) != MAIN_SCREEN:
			screens.append(String(t.screen))
	_ahead_queue = [screens]
	_read_ahead_next()


func _read_ahead_next() -> void:
	if _ahead_queue.is_empty() or not is_inside_tree():
		return
	var run := _worker()
	if not run.is_valid():
		return
	var head = _ahead_queue[0]
	var st = storage
	var u = ui
	var work := func():
		if head is Array:
			var ids: Array = []
			for s in head:
				ids.append(UiPanelPage.dialog_for(st, String(s)))
			return ids
		return UiPanelPage.PanelKit.read_ahead(st, u, int(head))
	var done := func(found):
		if found is Array:
			for i in found:
				if int(i) > 0 and not _ahead_seen.has(int(i)) and _ahead_seen.size() < READ_AHEAD_LIMIT:
					_ahead_seen[int(i)] = true
					_ahead_queue.append(int(i))
		if _ahead_queue.is_empty():
			print("inventory: %d dialogs read ahead" % _ahead_seen.size())
		elif is_inside_tree():
			get_tree().create_timer(READ_AHEAD_GAP).timeout.connect(_read_ahead_next)
	if run.call(work, done):
		_ahead_queue.pop_front()
	else:
		get_tree().create_timer(READ_AHEAD_GAP).timeout.connect(_read_ahead_next)   # the worker is at something else


# The game's worker (Game.run), when the game runs.
func _worker() -> Callable:
	var game = get_node_or_null("/root/Game") if is_inside_tree() else null
	return Callable(game, "run") if game != null and game.has_method("run") else Callable()


# Builds a page off the main thread and puts it on the screen when it is done. Without the
# game's worker (a check) it is built at once.
func _build_page(screen: String) -> void:
	if _pages.has(screen) or _building.has(screen):
		return
	var run := _worker()
	var page := UiPanelPage.new()
	var facts := _hero_facts()
	var from := Time.get_ticks_msec()
	var portion := Rules.whole("panel.page_portion", 600) if run.is_valid() else 0
	var work := func():
		if not page.setup(storage, ui, screen, facts, run):
			return false
		if portion > 0:
			page.take_apart(portion)
		return true
	var done := func(built):
		if not is_instance_valid(page):
			_building.erase(screen)
			return
		print("inventory: page %s built %s in %d ms" % [screen, str(built), Time.get_ticks_msec() - from])
		print("inventory: page %s reads: %s" % [screen, "; ".join(UiPanelPage.PanelKit.READ_LOG)])
		UiPanelPage.PanelKit.READ_LOG.clear()
		if not built:
			_building.erase(screen)
			page.free()
			_failed[screen] = true
			return
		page.close_asked.connect(close)
		page.visible = false
		root.add_child(page)
		if main_tabs != null:
			root.move_child(main_tabs, -1)
		_page_in(screen, page)
	if not run.is_valid():
		done.call(work.call())
		return
	_building[screen] = true
	if not run.call(work, done):
		# the worker is at something else: asked again a frame later
		_building.erase(screen)
		page.free()
		get_tree().process_frame.connect(_build_page.bind(screen), CONNECT_ONE_SHOT)


# A built page's portions, one a frame, then its first showing. Until then it is not among _pages: nobody asks a page in
# parts for anything. Without the worker (a check) it is whole already.
func _page_in(screen: String, page: UiPanelPage, portioned := false) -> void:
	if not is_instance_valid(page):
		_building.erase(screen)
		return
	if page.put_portion():
		get_tree().process_frame.connect(_page_in.bind(screen, page, true), CONNECT_ONE_SHOT)
		return
	page.set_skills(skills)
	page.set_paragon(paragon)
	if get_tree() != null and portioned:
		await get_tree().process_frame     # laying it out has a frame of its own
		if not is_instance_valid(page):
			_building.erase(screen)
			return
	_building.erase(screen)
	_pages[screen] = page
	page.visible = true
	page.place(root.size)                  # in the tree and shown: outside it comes out wrong
	page.visible = main_screen == screen
	if page.visible:
		page.fill()


# What a page shows of the hero: his class, level and the skills he has (hero.skills: power SNOs).
func _hero_facts() -> Dictionary:
	return {"class": int(inventory.class_sno), "level": int(inventory.level), "skills": hero.get("skills", [])}


## Shows a main page by its screen name (ui_main_tabs.gd: "Inventory" this panel, "Abilities",
## the class's page, ...). False when the strip has no such page.
var elsewhere := {}      # a tab's screen -> Callable: a window of its own in its place (mercenary_play.gd)
func show_main(screen: String) -> bool:
	if screen != MAIN_SCREEN and (main_tabs == null or main_tabs.tab_of(screen).is_empty() or _failed.has(screen)):
		return false
	if elsewhere.has(screen):      # a window of its own
		close()
		elsewhere[screen].call_deferred()
		return true
	main_screen = screen
	if main_tabs != null:
		main_tabs.select(screen)
	panel.visible = screen == MAIN_SCREEN
	for k in _pages:
		var page: UiPanelPage = _pages[k]
		page.visible = k == screen
		if page.visible:
			page.set_skills(skills)
			page.set_hero(_hero_facts())
			page.fill()
	if screen != MAIN_SCREEN and not _pages.has(screen):
		_build_page(screen)
	_hover = null
	if _tip != null:
		_hide_tip()
	if screen == MAIN_SCREEN and visible:
		refresh()
	return true


# ---- other dialogs' templates and parent styles ----

# Another dialog's record, held by a UiDialog of its own (its templates are built by it).
func _dialog(id: int) -> UiDialog:
	if not _dialogs.has(id):
		var d := UiDialog.new(storage, ui)
		d.templates_by_hash = true
		d.on_click = _clicked
		d.for_list = true   # the panel's own: its sheets of pictures are read ahead next run (ui_dialog.gd)
		# another dialog's record is kept for every panel and page (PanelKit.RECORDS), and may
		# have been read ahead under the loading screen (read_records)
		if id != DIALOG and not UiPanelPage.PanelKit.RECORDS.has(id):
			UiPanelPage.PanelKit.RECORDS[id] = ui.dialog(storage, id)
		d.dialog = dlg.dialog if id == DIALOG else UiPanelPage.PanelKit.RECORDS[id]
		_dialogs[id] = d
	return _dialogs[id]


# A dialog's named styles (ptStyles) by the hash of their names.
# The table costs a hash of every style's name (0.4 s of the panel's build for the dialogs its
# parent styles come from): for the dialogs read ahead it is made on the worker with their
# records (read_records, STYLES), for another here, once, with a line in the log.
static var STYLES := {}                      # dialog -> {hash of a style's name -> style}
func _styles_of(id: int) -> Dictionary:
	if not _styles.has(id):
		if STYLES.has(id):
			_styles[id] = STYLES[id]
		else:
			var from := Time.get_ticks_msec()
			_styles[id] = _styles_table(_dialog(id).dialog)
			print("inventory: the styles of dialog %d put in a table here: %d styles, %d ms" % [id, (_styles[id] as Dictionary).size(), Time.get_ticks_msec() - from])
	return _styles[id]


static func _styles_table(record) -> Dictionary:
	var by_hash := {}
	if record is Dictionary:
		for st in record.get("styles", []):
			by_hash[UiDialog.name_hash(String(st.name))] = st.style
	return by_hash


# A control of the panel's template as the record has it (for its overrides).
func _record_control(c: Dictionary, n: String) -> Dictionary:
	if String(c.get("name", "")) == n:
		return c
	for ch in c.get("children", []):
		var r := _record_control(ch, n)
		if not r.is_empty():
			return r
	return {}


# The panel instances templates of the dialog StyleWindows, which ui_dialog.gd leaves empty:
# Framing (PanelTemplate_Framing: the tiled style PanelFrame and the two filigrees),
# Inventory_Icon_Tabs (Secondary_Tabs), DecoDivider_Inventory (PanelTemplate_HorizontalDividerSpiked),
# InactiveOverlay. Each empty host is replaced by the template's tree, built with the host's
# overrides (tStyleOverrides) and with the host's own fields over the template root's, as
# ui_dialog.gd does for templates of the same dialog.
func _instance_foreign() -> void:
	var panel_record := {}
	for t in dlg.dialog.get("templates", []):
		if String(t.name) == PANEL_TEMPLATE:
			panel_record = t
	for n in panel.find_children("*", "Control", true, false):
		if not n.has_meta("ui_style") or n.get_child_count() > 0:
			continue
		var s: Dictionary = n.get_meta("ui_style")
		var id := int(s.get("template_ui", -1))
		if not id in FOREIGN_TEMPLATES:
			continue
		var fd := _dialog(id)
		var tmpl := {}
		for t in fd.dialog.get("templates", []):
			if UiDialog.name_hash(String(t.name)) == int(s.get("template_hash", 0)):
				tmpl = t
		if tmpl.is_empty():
			continue
		var ov := {}
		for o in _record_control(panel_record, String(n.name)).get("overrides", []):
			ov[String(o.path)] = o.style
		var d: Dictionary = tmpl.duplicate(true)
		d.name = String(n.name)
		for k in s.num:
			d.style.num[k] = s.num[k]
		var inst: Control = fd._make(d, ov)
		var host_parent := n.get_parent()
		var at := n.get_index()
		host_parent.remove_child(n)
		n.queue_free()
		host_parent.add_child(inst)
		host_parent.move_child(inst, at)
		dlg.nodes[String(inst.name)] = inst
		for k in fd.nodes:
			if not dlg.nodes.has(k):
				dlg.nodes[k] = fd.nodes[k]


# A control's hParentStyle names a style of a dialog's ptStyles by the hash of its name: this
# dialog's (Style_PaperDollSlot: 75 x 105 and the slot's frame; Style_BagGridContainer: 30 off
# each side, the plate Simple_Container; Style_PaperDollArsenal, ...), StyleWindows' (207620:
# PanelStyle_Container: the panel 780 wide at the right; PanelStyle_Content: 70 off the top and
# bottom, 23 off the sides, the plate HellGothicChill; PanelStyle_CurrencyWindow, ...) and
# StyleButtons' (3944: SortBag: the sort button's four pictures; TabSmall: the tab's plates
# BtnTab_*). ui_dialog.gd does not apply them, so here every field the control does not set
# itself is taken from its parent style (and that style's own parent), and the pictures the
# parent gives are added.
func _apply_parent_styles() -> void:
	var styles_from := Time.get_ticks_msec()
	var sheets_before: int = dlg._textures.size()
	var all: Array = [panel]
	all.append_array(panel.find_children("*", "Control", true, false))
	# for the log: where the loop's time goes (µs) and how many controls it met
	var took := {"the list of controls": 0, "parents' styles looked up": 0, "fields taken over": 0, "buttons styled": 0, "pictures set": 0}
	var met := {"controls": 0, "buttons": 0, "pictures": 0}
	var tick := Time.get_ticks_usec()
	took["the list of controls"] = tick - styles_from * 1000
	for n in all:
		if not n.has_meta("ui_style"):
			continue
		met.controls += 1
		var s: Dictionary = n.get_meta("ui_style")
		var added := {"type": String(s.get("type", "")), "num": {}, "images": {}, "snos": {}, "colors": {}}
		var from: Dictionary = s
		for depth in 4:
			var pid := int(from.get("parent_ui", -1))
			var ph := int(from.get("parent_hash", 0))
			if ph == 0:
				break
			tick = Time.get_ticks_usec()
			var p = _styles_of(pid if pid > 0 else DIALOG).get(ph)
			took["parents' styles looked up"] += Time.get_ticks_usec() - tick
			if not (p is Dictionary):
				break
			tick = Time.get_ticks_usec()
			for part in ["num", "images", "snos", "colors"]:
				for k in p[part]:
					if not s[part].has(k):
						s[part][k] = p[part][k]
						added[part][k] = p[part][k]
			took["fields taken over"] += Time.get_ticks_usec() - tick
			from = p
		tick = Time.get_ticks_usec()
		if n is Button:
			met.buttons += 1
			_style_button(n as Button, s, added)
			took["buttons styled"] += Time.get_ticks_usec() - tick
		elif added.images.has("hImageFrame") or added.snos.has("snoTiledStyle"):
			met.pictures += 1
			dlg._background(n, added)
			took["pictures set"] += Time.get_ticks_usec() - tick
	var took_texts: PackedStringArray = []
	for k in took:
		took_texts.append("%s %d ms" % [k, int(took[k]) / 1000])
	print("inventory: read ahead for the panel: %s" % READ_RECORDS_LOG)
	print("inventory: parent styles' loop: %s; %d controls, %d buttons, %d pictures" % [", ".join(took_texts), int(met.controls), int(met.buttons), int(met.pictures)])
	var from := Time.get_ticks_msec()
	_drop_stack_offsets()
	_centre_by_top()
	_justify_texts()
	var mid := Time.get_ticks_msec()
	_first_pictures()
	print("inventory: parent styles: the controls' own %d ms, offsets and texts %d ms, first pictures %d ms, %d sheets of pictures kept (%d first unpacked in this step)" % [from - styles_from, mid - from, Time.get_ticks_msec() - mid, dlg._textures.size(), dlg._textures.size() - sheets_before])


# A template's instance that gives one control's picture twice (tStyleOverrides with the same
# szPathToControl, each with an hImageFrame): HYPOTHESIS, the first counts. The panel's "armor"
# (the toughness) gives its "icon" the picture 2286723272 and then 1531981974, the template's
# own crossed swords; taken in order both numbers had the swords, and the game's screen shows a
# shield by the toughness.
func _first_pictures() -> void:
	var j = _raw_record(DIALOG)
	if not (j is Dictionary):
		return
	var todo: Array = [j]
	while not todo.is_empty():
		var o = todo.pop_back()
		if o is Array:
			todo.append_array(o)
			continue
		if not (o is Dictionary):
			continue
		if o.has("szName") and o.get("ptTemplateInstanceConfig") is Array:
			var first := {}
			var again := {}
			for cfg in o.ptTemplateInstanceConfig:
				if not (cfg is Dictionary):
					continue
				for ov in cfg.get("tStyleOverrides", []):
					var st = ov.get("tStyle", []) if ov is Dictionary else []
					if not (st is Array) or st.is_empty() or not (st[0] is Dictionary):
						continue
					var handle := _frame_of(st[0])
					if handle == 0:
						continue
					var path := String(ov.get("szPathToControl", ""))
					if first.has(path):
						again[path] = true
					else:
						first[path] = handle
			for path in again:
				var c := _sub(String(o.szName), String(path).get_file())
				var tex: Texture2D = dlg.image(int(first[path])) if c != null else null
				if tex == null:
					continue
				for k in c.get_children():
					if k is TextureRect and k.has_meta("ui_piece"):
						(k as TextureRect).texture = tex
						break
		for v in o.values():
			if v is Array or v is Dictionary:
				todo.append(v)


# The picture a raw style names as its frame (hOptionalUIWindowStyleFields.hImageFrame), 0 when none.
static func _frame_of(style: Dictionary) -> int:
	var win = style.get("hOptionalUIWindowStyleFields")
	if win is Dictionary and win.get("value") is Dictionary:
		win = win.value
	if not (win is Dictionary):
		return 0
	var f = win.get("hImageFrame")
	if f is Dictionary and f.get("value") is Dictionary:
		f = f.value
	return int(f.get("hImageHandle", 0)) if f is Dictionary else 0


# A control anchored to the middle (eVerticalAnchoring 1) is offset from it by its nTop.
# HYPOTHESIS: its nBottom is not used. ui_dialog.gd takes a positive nBottom off as well, which
# put a number's picture above the round plate it belongs in (Template_PrimaryStat's icon: 33
# high in the 50 high iconcontainer, nTop -2, nBottom 24: 6.5 by nTop alone, -17.5 with both).
# Default_Divider agrees with nTop alone (nTop -80 in the 678 high Stats: 255, the foot of
# MaterialsButton, nTop 195 nHeight 60).
func _centre_by_top() -> void:
	for n in panel.find_children("*", "Control", true, false):
		if not n.has_meta("ui_style"):
			continue
		var num: Dictionary = (n.get_meta("ui_style") as Dictionary).get("num", {})
		if int(num.get("eVerticalAnchoring", 0)) == 1 and float(num.get("nBottom", 0)) > 0.0:
			num.erase("nBottom")


# A text's place in its box: eTextJustify, HYPOTHESIS 1 left, 2 middle, 3 right (the hero's
# name and title have 2 in the banner; a core number's name has 1 and its value 3, at the two
# ends of the row; a primary number's name and value have 1), and flTextPaddingL / R, the room
# kept at the text's sides (8 before a primary number's name and value). ui_dialog.gd draws
# every text in the middle.
func _justify_texts() -> void:
	for n in panel.find_children("*", "Label", true, false):
		if not n.has_meta("ui_style"):
			continue
		var num: Dictionary = (n.get_meta("ui_style") as Dictionary).get("num", {})
		# the text's own colour (rgbaForeground: a primary number's value is the gold
		# 219, 168, 100), which ui_dialog.gd gives only to the windows it calls linked
		var colors: Dictionary = (n.get_meta("ui_style") as Dictionary).get("colors", {})
		if colors.has("rgbaForeground") and not colors.has("rgbaTextColor"):
			(n as Label).add_theme_color_override("font_color", colors.rgbaForeground)
		if int(num.get("bTextAllCaps", 0)) != 0:
			(n as Label).uppercase = true        # the hero's name
			(n as Label).clip_text = false       # a capital's accent stands above the line
			# one line (nTextLinesBeforeTruncation 1): a wrapping text that is not cut asks for the height it
			# has at no width, and pushed the title down
			(n as Label).autowrap_mode = TextServer.AUTOWRAP_OFF
		match int(num.get("eTextJustify", 2)):
			1: (n as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			3: (n as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var left := float(num.get("flTextPaddingL", 0))
		var right := float(num.get("flTextPaddingR", 0))
		if left > 0.0 or right > 0.0:
			var pad := StyleBoxEmpty.new()
			pad.content_margin_left = maxf(left, 0.0)
			pad.content_margin_right = maxf(right, 0.0)
			(n as Label).add_theme_stylebox_override("normal", pad)


# A stack places its children itself, one after another along its way. HYPOTHESIS: a child's
# own offsets along that way are not margins but what the editor left of its place before the
# stack laid it out, and the game does not use them. The panel's stacks agree on it:
#   paperdoll_leftCol: paperdoll_head nTop 38 nBottom 639, paperdoll_torso nTop 146, ... (105
#     high each: places down the whole doll);
#   Hero_Info_Stack: Hero_Name nTop 20 nBottom 883, HeroInfoDivider nTop 36, Hero_Title nTop 45
#     nBottom 883 (24 high: 20, then 45);
#   CoreStatStack / StatStack: every Template_SecondaryStat and Template_PrimaryStat comes with
#     its template's nBottom 1129 (its place on the 1200 high sheet);
#   Template_Currencies (a row): Currencies_icons nWidth 40 nRight -22, Currencies_divideline
#     nWidth 20 nRight -20, and the gold's instance makes the picture 30 wide without touching
#     nRight: as margins the number would start 8 into a 30 wide coin.
# ui_dialog.gd's stack rule adds them up (the title came 1020 below the name, the gold's number
# lay on its coin), so they are dropped here; offsets across the stack's way stay
# (no record states the rule: it stays a HYPOTHESIS).
# A stack with unk_f89660f 1: HYPOTHESIS, it is as long as what it holds, whatever its own
# nHeight says. Of the dialog's stacks with the field only Template_PrimaryStat's textstack has
# a length of its own (nHeight 88), and on the game's screen the two numbers stand 80 apart
# (their stack's spacing 35 and some 45: the name's line, the spacing -6, the value's 30) with
# the value right under its name; at 88 they stood 123 apart and the value 56 under the name.
# (An earlier reading, that the field makes the offsets margins, gave that wrong picture.)
func _drop_stack_offsets() -> void:
	var all: Array = [panel]
	all.append_array(panel.find_children("*", "Control", true, false))
	for n in all:
		if not n.has_meta("ui_style"):
			continue
		var s: Dictionary = n.get_meta("ui_style")
		if not String(s.get("type", "")) in STACK_TYPES:
			continue
		if float((s.get("num", {}) as Dictionary).get(STACK_MARGINS, 0)) != 0.0 and float((s.get("num", {}) as Dictionary).get("bHorizontal", 0)) == 0.0:
			(s.get("num", {}) as Dictionary).erase("nHeight")
		var along := ["nLeft", "nRight"] if float((s.get("num", {}) as Dictionary).get("bHorizontal", 0)) != 0.0 else ["nTop", "nBottom"]
		for k in n.get_children():
			if k.has_meta("ui_style") and not k.has_meta("ui_piece"):
				var ks: Dictionary = k.get_meta("ui_style")
				for f in along:
					(ks.get("num", {}) as Dictionary).erase(f)


# A button's look from the fields a parent style gave it: a picture per state (hImageFrame,
# hImageFrameMouseOver, hImageFramePressed, hImageFrameDisable) or a tiled style per state
# (snoBtnTiledStyleNormal, ...MouseOver, ...Pressed, ...Disabled), as ui_dialog.gd draws a
# button's own.
func _style_button(b: Button, s: Dictionary, added: Dictionary) -> void:
	var states := [
		["normal", "hImageFrame", "snoBtnTiledStyleNormal"], ["hover", "hImageFrameMouseOver", "snoBtnTiledStyleMouseOver"],
		["pressed", "hImageFramePressed", "snoBtnTiledStylePressed"], ["disabled", "hImageFrameDisable", "snoBtnTiledStyleDisabled"],
	]
	for st in states:
		if not added.images.has(st[1]) and not added.snos.has(st[2]):
			continue
		var sb: StyleBox = null
		if s.images.has(st[1]):
			var tex: Texture2D = dlg.image(int(s.images[st[1]]))
			if tex != null:
				var t := StyleBoxTexture.new()
				t.texture = tex
				sb = t
		elif s.snos.has(st[2]):
			# made once a style (ui_dialog.gd cuts and scales the picture anew at every call);
			# the buttons share the box, none changes it
			var tiled := int(s.snos[st[2]])
			if not TILED_BOXES.has(tiled):
				TILED_BOXES[tiled] = dlg.tiled_stylebox(tiled)
			sb = TILED_BOXES[tiled]
		if sb == null:
			continue
		b.add_theme_stylebox_override(st[0], sb)
		if st[0] == "normal":
			b.add_theme_stylebox_override("focus", sb)
		elif st[0] == "pressed":
			b.add_theme_stylebox_override("hover_pressed", sb)


static var TILED_BOXES := {}                 # tiled style -> its style box


# A dialog's whole record (one copy for every window). Nothing writes into what it returns.
func _raw_record(id: int):
	return UiDialog.raw_record(storage, id)


# The pictures of the tabs. They are in the tIcon group of a style (hOptionalUIControlIconFields),
# which the native module does not hand over, so they are read from the records themselves:
#   the panel's overrides of Inventory_Icon_Tabs: hImageFrameIcon per tab (Tab_2 the gear's, ...),
#   the tab's template (StyleWindows, Secondary_IconTab_Template): the picture's box, fLeft 7,
#   fTop 7, nButtonIconWidth 42, nButtonIconHeight 38.
# A tab's own override may move its picture (Tab_4: fLeft 8, nButtonIconWidth 40), and names
# the tab (hTooltipText: a label of the string list H2OLayout, by the hash of its name).
# Returns {"icons": {tab control name: image handle}, "box": Rect2 or null,
# "own": {tab control name: {field: number}}, "tips": {tab control name: [string list, label hash]}}.
func _tab_icons() -> Dictionary:
	var out := {"icons": {}, "box": null, "own": {}, "tips": {}}
	var j = _raw_record(DIALOG)
	if j is Dictionary:
		for t in j.get("tTemplates", []):
			if String(t.get("szName", "")) != PANEL_TEMPLATE:
				continue
			var host := _raw_control(t, TAB_HOST)
			for cfg in host.get("ptTemplateInstanceConfig", []):
				for o in cfg.get("tStyleOverrides", []):
					var st: Array = o.get("tStyle", [])
					if st.is_empty() or not (st[0] is Dictionary):
						continue
					var tab_name := String(o.get("szPathToControl", ""))
					var fields := _icon_fields(st[0])
					var f = fields.get("hImageFrameIcon")
					if f is Dictionary and f.get("value") is Dictionary:
						out.icons[tab_name] = int(f.value.get("hImageHandle", 0))
					var own := {}
					for key in ["fLeft", "fTop", "nButtonIconWidth", "nButtonIconHeight"]:
						if fields.has(key):
							own[key] = _plain_number(fields[key])
					out.own[tab_name] = own
					var win = st[0].get("hOptionalUIWindowStyleFields", {})
					var tip = win.get("hTooltipText") if win is Dictionary else null
					if tip is Dictionary and tip.get("value") is Dictionary:
						var list = tip.value.get("snoStringList")
						if list is Dictionary and int(tip.value.get("szLabel", 0)) != 0:
							out.tips[tab_name] = [int(list.get("sno", 0)), int(tip.value.szLabel)]
	for id in FOREIGN_TEMPLATES:
		var fj = _raw_record(id)
		if not (fj is Dictionary):
			continue
		for t in fj.get("tTemplates", []):
			if String(t.get("szName", "")) != TAB_TEMPLATE:
				continue
			var st: Array = t.get("ptInlineStyle", [])
			if st.is_empty() or not (st[0] is Dictionary):
				continue
			var f := _icon_fields(st[0])
			if f.has("nButtonIconWidth") and f.has("nButtonIconHeight"):
				out.box = Rect2(_plain_number(f.get("fLeft", 0)), _plain_number(f.get("fTop", 0)),
					_plain_number(f.nButtonIconWidth), _plain_number(f.nButtonIconHeight))
	return out


func _icon_fields(style: Dictionary) -> Dictionary:
	var icon = style.get("tIcon", {})
	var f = icon.get("hOptionalUIControlIconFields", {}) if icon is Dictionary else {}
	return f if f is Dictionary else {}


# A number of a record's field, written plainly or as a bindable value ({value: ...}).
func _plain_number(v) -> float:
	if v is Dictionary:
		v = v.get("value", 0)
	return float(v) if (v is float or v is int) else 0.0


func _raw_control(c: Dictionary, n: String) -> Dictionary:
	if String(c.get("szName", "")) == n:
		return c
	for ch in c.get("arChildren", []):
		if ch is Dictionary:
			var r := _raw_control(ch, n)
			if not r.is_empty():
				return r
	return {}


# ---- which controls are on ----

# A control is off when its style says bActive 0 (the record's own state at rest), on otherwise;
# then our own lists, the class's weapon group and the hidden pages.
func _apply_states() -> void:
	for n in panel.find_children("*", "Control", true, false):
		if not n.has_meta("ui_style"):
			continue
		var s: Dictionary = n.get_meta("ui_style")
		var num: Dictionary = s.get("num", {})
		if num.has("bActive") and int(num.bActive) == 0 and not String(n.name) in SHOWN:
			(n as Control).visible = false
		if String(n.name) in HIDDEN:
			(n as Control).visible = false
	var ranged: bool = inventory.has_slot("two_hand_ranged")
	var arsenal: bool = inventory.has_arsenal()
	for g in GROUP_ARMS:
		_show(g, not arsenal)
	_show(GROUP_ARSENAL, arsenal and not ranged)
	_show(GROUP_ARSENAL_RANGED, arsenal and ranged)


func _node(n: String) -> Control:
	var c = dlg.nodes.get(n)
	return c if c is Control else null


func _show(n: String, on: bool) -> void:
	var c := _node(n)
	if c != null:
		c.visible = on


# The control of a slot of this class.
func _slot_control(slot: String) -> Control:
	if inventory.has_slot("two_hand_ranged") and SLOT_CONTROLS_RANGED.has(slot):
		return _node(SLOT_CONTROLS_RANGED[slot])
	return _node(String(SLOT_CONTROLS.get(slot, "")))


## Gives the panel the hero's learned skills (viewer/skills.gd; prologue.gd's `skills`).
func set_skills(p_skills) -> void:
	skills = p_skills
	for k in _pages:
		(_pages[k] as UiPanelPage).set_skills(skills)


# ---- cells ----

func _make_cells() -> void:
	for slot in inventory.slots():
		var host := _slot_control(slot)
		if host == null:
			continue
		var c := _new_cell()
		c.slot = slot
		# the kind's shape on an empty slot (SLOT_SHAPES), under the cell
		var shape_tex: Texture2D = dlg.image(int(SLOT_SHAPES.get(slot, 0))) if int(SLOT_SHAPES.get(slot, 0)) != 0 else null
		if shape_tex != null:
			var shape := TextureRect.new()
			shape.name = "SlotShape"
			shape.texture = shape_tex
			shape.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			shape.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			shape.mouse_filter = Control.MOUSE_FILTER_IGNORE
			shape.set_anchors_preset(Control.PRESET_FULL_RECT)
			shape.anchor_left = SLOT_SHAPE_INSET
			shape.anchor_top = SLOT_SHAPE_INSET
			shape.anchor_right = 1.0 - SLOT_SHAPE_INSET
			shape.anchor_bottom = 1.0 - SLOT_SHAPE_INSET
			host.add_child(shape)
			_slot_shapes[slot] = shape
		host.add_child(c)
		_slot_cells[slot] = c
	for t in BAG_GRIDS:
		var grid := _node(BAG_GRIDS[t])
		if grid == null:
			continue
		# the lines between the cells, under them (see GridLines)
		if _line_h == null and _line_v == null:
			_line_h = dlg.image(GRID_LINE_ACROSS)
			_line_v = dlg.image(GRID_LINE_DOWN)
		var lines := GridLines.new()
		lines.name = "GridLines"
		lines.across = _line_h
		lines.down = _line_v
		lines.color = GRID_LINE_COLOR
		lines.width = GRID_LINE_WIDTH
		grid.add_child(lines)
		_grid_lines[int(t)] = lines
		var list: Array = []
		for i in inventory.cells(t).size():
			var c := _new_cell()
			c.tab = int(t)
			c.index = i
			grid.add_child(c)
			list.append(c)
		_bag_cells[int(t)] = list
	var stack := _node(TAB_STACK)
	if stack != null:
		var icons := _tab_icons()
		for b in stack.get_children():
			if not (b is Button) or not b.has_meta("ui_style") or not (b as Button).visible:
				continue
			var s: Dictionary = b.get_meta("ui_style")
			var value := int((s.get("num", {}) as Dictionary).get("nRadioButtonValue", 0))
			# a tab whose page we do not draw (its window is under a control of HIDDEN: the
			# talisman's) is not offered
			if not BAG_WINDOWS.has(value) or value in TABS_NOT_OFFERED or not _drawn(_node(BAG_WINDOWS[value])) or _tab_buttons.has(value):
				b.visible = false
				continue
			_tab_buttons[value] = b
			(b as Button).text = ""
			# OURS: a gem dragged over a tab opens it, so it can be let go on a thing lying there
			var opens := func(_at, data) -> bool:
				if data is Dictionary and data.has("inventory_cell") and tab != value and inventory.cells(value).any(func(there): return _takes(there, instance_of(data.inventory_cell))):
					show_tab.call_deferred(value)
				return false
			(b as Button).set_drag_forwarding(Callable(), opens, Callable())
			# Ours: the tab's plates (TabSmall's BtnTab_* tiled styles) ask for their edges' width
			# as the button's least size, wider than the tab (161 against 56), and a button laid
			# out again was put that far from the one before it; the plates keep their edges but
			# ask for nothing.
			for state in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
				if (b as Button).has_theme_stylebox_override(state):
					var plate: StyleBox = (b as Button).get_theme_stylebox(state).duplicate()
					plate.set_content_margin_all(0.0)
					(b as Button).add_theme_stylebox_override(state, plate)
			# the chosen tab's picture: hImageFrameIconSelected of Secondary_IconTab_Template
			var mark: Texture2D = dlg.image(int((s.get("images", {}) as Dictionary).get("hImageFrameIconSelected", 0)))
			if mark != null:
				_tab_marks[value] = _picture(b, mark)
			# The tab's size. The record gives a tab none (TabSmall and the template set no nWidth
			# or nHeight; the overrides of Tab_6 and Tab_7 write 0). HYPOTHESIS: the picture's box
			# with its offset on each side, 7 + 42 + 7 by 7 + 38 + 7 = 56 x 52; the strip
			# (Secondary_Tabs) is nHeight 52, which agrees.
			var box = icons.box
			_tab_names[value] = _text_by_hash(icons.tips.get(String(b.name), []))
			if box is Rect2:
				if float(s.num.get("nWidth", 0)) <= 0:
					s.num["nWidth"] = box.position.x * 2.0 + box.size.x
				if float(s.num.get("nHeight", 0)) <= 0:
					s.num["nHeight"] = box.position.y * 2.0 + box.size.y
			var pic: Texture2D = dlg.image(int(icons.icons.get(String(b.name), 0)))
			if pic != null:
				var tr := _picture(b, pic)
				if box is Rect2:
					var own: Dictionary = icons.own.get(String(b.name), {})
					tr.set_anchors_preset(Control.PRESET_TOP_LEFT)
					tr.position = Vector2(float(own.get("fLeft", box.position.x)), float(own.get("fTop", box.position.y)))
					tr.size = Vector2(float(own.get("nButtonIconWidth", box.size.x)), float(own.get("nButtonIconHeight", box.size.y)))


# A text of a string list by the hash of its label (a record's szLabel): the labels' names are
# hashed as control names are (ui_dialog.gd name_hash). `ref`: [string list, label hash].
var _label_hashes := {}                      # string list -> {label hash: label}
func _text_by_hash(ref: Array) -> String:
	if ref.size() < 2 or int(ref[0]) <= 0:
		return ""
	var list := int(ref[0])
	if not _label_hashes.has(list):
		var by_hash := {}
		var all = storage.texts(list)
		if all is Dictionary:
			for label in all:
				by_hash[UiDialog.name_hash(String(label))] = String(label)
		_label_hashes[list] = by_hash
	var label := String((_label_hashes[list] as Dictionary).get(int(ref[1]), ""))
	return GameText.plain(String(storage.text(list, label)), {"female": bool(hero.get("female", false))}) if label != "" else ""


# Whether a control is one we draw: it and no control above it is in HIDDEN.
func _drawn(c: Control) -> bool:
	if c == null:
		return false
	var n: Node = c
	while n != null and n != panel:
		if String(n.name) in HIDDEN:
			return false
		n = n.get_parent()
	return true


func _picture(host: Control, tex: Texture2D) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(tr)
	return tr


func _new_cell() -> ItemCell:
	var c := ItemCell.new()
	c.screen = self
	c.over.add_theme_stylebox_override("panel", _highlight)
	var f := dlg.font(FONT)
	if f != null:
		c.count.add_theme_font_override("font", f)
	c.count.add_theme_font_size_override("font_size", COUNT_SIZE)
	c.count.add_theme_color_override("font_outline_color", Color.BLACK)
	c.count.add_theme_constant_override("outline_size", COUNT_RIM)
	return c


## The item a cell shows, {} when it is empty.
func instance_of(c: Control) -> Dictionary:
	var cell := c as ItemCell
	if cell == null:
		return {}
	if cell.slot != "":
		return inventory.equipped.get(cell.slot, {})
	return inventory.cell(cell.tab, cell.index)


# The item's picture: its icon for the hero's class and body (items.icon_for: armour has one
# picture per class and sex in ItemDefinition.tInvImages), cut from the sheet ui_dialog.gd keeps.
func _icon(inst: Dictionary) -> Texture2D:
	var sno := int(inst.get("sno", 0))
	if _icons.has(sno):
		return _icons[sno]
	var ic: Dictionary = items.icon_for(sno, inventory.class_sno, bool(hero.get("female", false)))
	if not ic.has("texture"):
		ic = inst.get("icon", {})
	var tex: Texture2D = null
	if ic.has("texture") and ic.has("uv"):
		var base: Texture2D = dlg._texture(int(ic.texture))
		if base != null:
			var at := AtlasTexture.new()
			at.atlas = base
			var uv: Rect2 = ic.uv
			var sz := Vector2(base.get_width(), base.get_height())
			at.region = Rect2(uv.position * sz, uv.size * sz)
			tex = at
	_icons[sno] = tex
	return tex


func _quality_color(q: int) -> Color:
	var e: Array = QUALITY_COLORS[clampi(q, 0, QUALITY_COLORS.size() - 1)]
	var table: Dictionary = GameText.font_colors(storage)
	for n in e[0]:
		var h: int = GameText.token_hash(String(n))
		if table.has(h):
			return table[h]
	return e[1]


func _fill_cell(c: ItemCell) -> void:
	var inst := instance_of(c)
	c.sockets = _socket_marks(inst)
	c.marks.queue_redraw()
	if c.slot != "" and _slot_shapes.has(c.slot) and is_instance_valid(_slot_shapes[c.slot]):
		(_slot_shapes[c.slot] as Control).visible = inst.is_empty()
	if inst.is_empty():
		c.icon.texture = null
		c.count.text = ""
		c.back.visible = false
		return
	c.icon.texture = _icon(inst)
	var n := int(inst.get("count", 1))
	c.count.text = str(n) if n > 1 else ""
	# The game's grey plate in the quality's colour behind the picture (ui_item_plate.gd, shared
	# with the stash); an item of no quality has none.
	var q := int(inst.get("quality", 0))
	if q > 0:
		ItemPlate.dress(c.back, _quality_color(q))
	else:
		ItemPlate.clear(c.back)


# The pictures of a thing's sockets: the frames of the texture 3042, the plain one from the tooltip's
# Template_Socket (dialog 4046), and what lies in it. HYPOTHESIS: the texture's other frame is a rune's.
func _socket_marks(inst: Dictionary) -> Array:
	var out := []
	for i in int(inst.get("sockets", 0)):
		var sno: int = inventory.held(inst, i)
		out.append([dlg.image(SOCKET_RUNE if Runes.part(items, sno) != "" else SOCKET_PLAIN), _icon(items.item(sno)) if sno > 0 else null])
	return out


## Writes the inventory's state into the panel: pictures, counts, texts, the gold.
# Not while the screen is shut (open() does it), and not while the game's worker reads the
# storage (a cell's picture and a text may be read from it here): then a frame later.
func refresh() -> void:
	if panel == null or not visible:
		return
	if _storage_busy():
		if not _refresh_again and is_inside_tree():
			_refresh_again = true
			get_tree().process_frame.connect(_refresh_later, CONNECT_ONE_SHOT)
		return
	# the tooltips of what is shown, read ahead (see _show_tip); the kept ones of things gone are let go
	var kept := {}
	for inst in inventory.equipped.values():
		kept[inst] = _lines_of(inst)
	for inst in inventory.cells(tab):
		if not (inst as Dictionary).is_empty():
			kept[inst] = _lines_of(inst)
	_tip_lines = kept
	for slot in _slot_cells:
		_fill_cell(_slot_cells[slot])
	for t in _bag_cells:
		for c in _bag_cells[t]:
			_fill_cell(c)
	# The hero's texts. Hero_Name is the hero's name, Hero_Title its title line (ours: the class's
	# name, items.class_name_of), level_val the level.
	_set_text(_node("Hero_Name"), String(hero.get("name", "")) if String(hero.get("name", "")) != "" else _class_name())
	# the title line: the hero's title; without one the game's "no title chosen" (string list
	# PlayerProfile, TitleNone; the control's own record text is a hint about the profile)
	var title := String(hero.get("title", ""))
	if title != "" or _no_title != "":
		_set_text(_node("Hero_Title"), title if title != "" else _no_title)
	_set_text(_sub("Hero_Level", "level_val"), str(int(inventory.level)))
	# The numbers (Template_PrimaryStat / Template_SecondaryStat: the text "val"). The record has
	# three primary ones: attack (its name is the text "weapon damage"), armor (its name is the
	# text "toughness") and hitpoints (bActive 0: not shown), then the four core ones. Their
	# values are inventory.gd's (weapon_dps, toughness, whole_life, core_stat: each says what of it
	# is the records' and what is ours); a caller that knows better gives its own (set_stats).
	var shown := {
		"attack": roundi(inventory.weapon_dps()),
		"armor": roundi(inventory.toughness(float(stats.get("hitpoints", -1.0)))),
		"hitpoints": roundi(inventory.whole_life()),
		"strength": inventory.core_stat("Strength"),
		"intelligence": inventory.core_stat("Intelligence"),
		"willpower": inventory.core_stat("Willpower"),
		"dexterity": inventory.core_stat("Dexterity"),
	}
	for k in stats:
		shown[k] = stats[k]
	for k in shown:
		_set_text(_sub(k, "val"), _number(int(shown[k])))
	# Gold: Inventory_Currencies_Text's Currencies_dynamictext.
	_set_text(_sub("Inventory_Currencies_Text", "Currencies_dynamictext"), _number(int(inventory.gold())))
	_layout()
	if _hover != null:
		_show_tip(_hover)


## The hero's numbers when the caller knows them better than inventory.gd (stats.gd's life with
## what a fight changed): any of attack, armor (the shown toughness), hitpoints (the life the
## toughness is counted from when armor is not given), strength, intelligence, willpower,
## dexterity.
func set_stats(p_stats: Dictionary) -> void:
	stats = p_stats
	if visible:
		refresh()


# The class's shown name: the string list 4118, label "PlayerClass" + the class record's name
# ("PlayerClassBarbarian"), a text with a form per gender ("|5male:female;"), as menu.gd reads it.
var _class_shown = null                  # read once (at setup's first refresh): not at every refresh in play
func _class_name() -> String:
	if _class_shown == null:
		_class_shown = _read_class_name()
	return _class_shown


func _read_class_name() -> String:
	var rec := String(storage.sno_info(int(inventory.class_sno)).get("name", ""))
	var t := String(storage.text(CLASS_NAMES, "PlayerClass" + rec))
	if t == "":
		return String(items.class_name_of(inventory.class_sno))
	return GameText.plain(t, {"female": bool(hero.get("female", false))})


func _sub(parent_name: String, child_name: String) -> Control:
	var p := _node(parent_name)
	if p == null:
		return null
	var c = p.find_child(child_name, true, false)
	return c if c is Control else null


func _set_text(c: Control, text: String) -> void:
	if c is Label:
		(c as Label).text = text


# Ours: thousands apart by a thin space, as the game's Polish texts write large numbers.
func _number(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = THOUSANDS + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


# ---- layout ----

# A stack with unk_4c24000 1 and a length of its own along its way: HYPOTHESIS, what it holds
# stands in the middle of that length, not at its start. The primary numbers' StatStack is 230
# high and holds two rows (50, the spacing 35, 50): from the start the first row stood against
# the MaterialsButton above it (the button ends at 255 of Stats, the stack begins at 252); in
# the middle it stands 47 lower, and on the game's screen the first number's picture is some 44
# under the button. The dialog's two other stacks with the field have no length of their own
# (CurrencyStack) or fill their holder (CoreStatStack) and are left as they are.
const STACK_CENTRED := "unk_4c24000"
# ours: the meaning given to that field is our own guess (HYPOTHESIS), so it can be
# switched off in the rules
static var CENTRE_STACKS: bool = Rules.flag("inventory.centre_stacks", true)
func _centre_stacks() -> void:
	if not CENTRE_STACKS:
		return
	for n in panel.find_children("*", "Control", true, false):
		if not n.has_meta("ui_style"):
			continue
		var st: Dictionary = n.get_meta("ui_style")
		var num: Dictionary = st.get("num", {})
		if not String(st.get("type", "")) in STACK_TYPES or float(num.get(STACK_CENTRED, 0)) == 0.0:
			continue
		var across := float(num.get("bHorizontal", 0)) != 0.0
		if float(num.get("nWidth" if across else "nHeight", 0)) <= 0.0 or int(num.get("eHorizontalAnchoring" if across else "eVerticalAnchoring", 0)) == 3:
			continue
		var first := INF
		var last := -INF
		var kids: Array = []
		for k in n.get_children():
			if k is Control and (k as Control).visible and k.has_meta("ui_style") and not k.has_meta("ui_piece"):
				var kc := k as Control
				first = minf(first, kc.position.x if across else kc.position.y)
				last = maxf(last, (kc.position.x + kc.size.x) if across else (kc.position.y + kc.size.y))
				kids.append(kc)
		if kids.is_empty():
			continue
		var length: float = (n as Control).size.x if across else (n as Control).size.y
		var shift := (length - (last - first)) / 2.0 - first
		if absf(shift) < 0.5:
			continue
		for kc in kids:
			if across:
				kc.position.x += shift
			else:
				kc.position.y += shift


func _layout() -> void:
	if root == null or panel == null:
		return
	var k := size.y / UiDialog.DESIGN.y if size.y > 0 else 1.0
	var area := Vector2(size.x / k, UiDialog.DESIGN.y)
	root.scale = Vector2(k, k)
	root.size = area
	dlg._place(panel, {}, area)
	_centre_stacks()
	_backing.position = panel.position
	_backing.size = panel.size
	if main_tabs != null:
		main_tabs.place(area)
	for screen_name in _pages:
		(_pages[screen_name] as UiPanelPage).place(area)
	for slot in _slot_cells:
		var c: ItemCell = _slot_cells[slot]
		c.position = Vector2.ZERO
		c.size = (c.get_parent() as Control).size
	if _model_view != null and _model_view.visible:
		_size_model()
	# The bag: COLUMNS x ROWS cells across the container, CELL_GAP between two columns.
	var cols: int = inventory.COLUMNS
	var rows: int = inventory.ROWS
	for t in _bag_cells:
		var grid := _node(BAG_GRIDS[t])
		var room: Vector2 = grid.size
		if room.x < 1.0 or room.y < 1.0:
			room = GRID_SIZE
		var cw := (room.x - CELL_GAP * (cols - 1)) / cols
		var ch := room.y / rows
		var list: Array = _bag_cells[t]
		for i in list.size():
			var c: ItemCell = list[i]
			c.position = Vector2((i % cols) * (cw + CELL_GAP), (i / cols) * ch)
			c.size = Vector2(cw, ch)
		var lines: GridLines = _grid_lines.get(t)
		if lines != null:
			lines.position = Vector2.ZERO
			lines.size = room
			lines.cols = cols
			lines.rows = rows
			lines.step = Vector2(cw + CELL_GAP, ch)
			lines.queue_redraw()


# ---- tabs ----

## Shows a tab of the bag (inventory.gd TAB_*): its window on, the others off.
func show_tab(t: int) -> void:
	if not BAG_WINDOWS.has(t) or _node(BAG_WINDOWS[t]) == null:
		return
	tab = t
	# The strip's Tab_Name: HYPOTHESIS, the chosen tab's name, which the record keeps as the
	# tab's tooltip text (its own hText is empty: "Header Name here" is the editor's preview).
	_set_text(_node(TAB_NAME), String(_tab_names.get(t, "")))
	for k in BAG_WINDOWS:
		_show(BAG_WINDOWS[k], int(k) == t)
	for k in _tab_buttons:
		# the chosen tab shows its hImageFrameIconSelected; ours when the record gives none: the
		# others dimmed
		if _tab_marks.has(k):
			(_tab_marks[k] as Control).visible = int(k) == t
		else:
			(_tab_buttons[k] as Control).modulate = Color(1, 1, 1, 1) if int(k) == t else Color(TAB_DIM, TAB_DIM, TAB_DIM, 1)
	refresh()


func _clicked(control_name: String, control) -> void:
	for k in _tab_buttons:
		if _tab_buttons[k] == control:
			show_tab(int(k))
			return
	if control_name == CLOSE_BUTTON:
		close()
	elif SORT_BUTTONS.has(control_name):
		inventory.sort_tab(int(SORT_BUTTONS[control_name]))
	elif control_name == SORT_CURRENT:
		inventory.sort_tab(tab)
	elif control_name == NUMBERS_BUTTON:
		show_numbers()


# The hero's statistics (ui_hero_numbers.gd), built when first asked for: beside the panel, over it in the tree as the record has it.
const UiHeroNumbers = preload("res://viewer/ui_hero_numbers.gd")
const NUMBERS_BUTTON := "MaterialsButton"
var numbers_window: UiHeroNumbers
func show_numbers() -> void:
	if numbers_window == null:
		if _storage_busy():
			get_tree().process_frame.connect(show_numbers, CONNECT_ONE_SHOT)
			return
		numbers_window = UiHeroNumbers.new()
		numbers_window.name = "HeroNumbers"
		panel.add_child(numbers_window)
		if not numbers_window.setup(storage, ui, inventory):
			return
		numbers_window.told.connect(_show_words)
		numbers_window.showed.connect(_show_material)
	if numbers_window.is_open():
		numbers_window.close()
		return
	var at := _node(UiHeroNumbers.PLACE)
	numbers_window.open(panel.size, (at.get_meta("ui_style", {}) as Dictionary).get("num", {}) if at != null else {})


# A material's tooltip, as a thing's (bAutoItemTooltip), beside its row.
var _material := 0      # the one waited for
func _show_material(c: Control, item: int) -> void:
	_material = item
	while _storage_busy():
		await get_tree().process_frame
	if _material != item or not is_instance_valid(c) or not c.is_visible_in_tree():
		return
	var it: Dictionary = items.item(item)
	if it.is_empty():
		return
	_fill_tip(_tip_box, it, size.y / UiDialog.DESIGN.y if size.y > 0 else 1.0, "", [])
	_tip_worn.visible = false
	_tip.visible = true
	_tip.reset_size()
	_place_tip.call_deferred(c)


# Words of the game beside a control, in the things' tooltip; none: it goes.
func _show_words(c: Control, text: String) -> void:
	_material = 0
	if c == null or text == "":
		_hide_tip()
		return
	_clear_tip(_tip_box)
	_write_tip(_tip_box, Array(text.split("\n")).map(func(l): return {"kind": "text", "markup": l}), size.y / UiDialog.DESIGN.y if size.y > 0 else 1.0, 0)
	_tip_worn.visible = false
	_tip.visible = true
	_tip.reset_size()
	_place_tip.call_deferred(c)


# ---- the mouse ----
# Ours, as the game plays (its buttons' actions are numbers with no names in the record: the
# cell's tOnClick / tOnDragTargetRelease 1407, tOnDragStart 1410, tOnTooltip 1416,
# tOnRightClick 1424): drag an item onto a slot, a cell or out of the panel; right click or
# double click wears it, takes it off, or uses it. A gem is dragged onto a thing with a free socket, or right
# clicked: into the first worn thing that takes it (HYPOTHESIS: the game's "QuickSocket"). Let go on a taken
# socket it changes places with what lies there ("SocketSwap"). Ctrl and the right click take out the gem under
# the mouse, else the thing's last (OURS: inventory.gd take_gem). Runes go the same way.

func _hovered(c: Control) -> void:
	_hover = c
	(c as ItemCell).over.visible = true
	_show_tip(c)


func _unhovered(c: Control) -> void:
	(c as ItemCell).over.visible = false
	if _hover == c:
		_hover = null
		_hide_tip()


# Beside an open shop, chest or craftsman a thing of the bag goes there instead: the tooltip's texts name that
# click ("QuickSell", "QuickMoveToStash", "QuickSalvage"). Set by the caller: func(tab, index) -> bool, whether
# such a window is open.
var hand_over := Callable()
var more_lines: Array[Callable] = []       # each: a thing -> further lines of its tip [[text, colour]]; one that has some is used by a click (dungeon_keys.gd, caches.gd)
func _told_of(inst: Dictionary) -> Array:
	var out := []
	for f in more_lines:
		if f.is_valid():
			out.append_array(f.call(inst))
	return out


func _act(c: ItemCell) -> void:
	var inst := instance_of(c)
	if inst.is_empty():
		return
	if c.slot == "" and hand_over.is_valid() and hand_over.call(c.tab, c.index):
		return
	if c.slot != "":
		inventory.unequip(c.slot)
	elif inventory.can_equip(inst):
		inventory.equip_from(c.tab, c.index)
	elif _gem_taker(inst) != "":
		inventory.put_gem(inventory.equipped[_gem_taker(inst)], c.tab, c.index)
	elif String(inst.get("kind", "")) in ["potion", "consumable"] or not _told_of(inst).is_empty():      # (a dungeon's key, a cache)
		# what the use does is the caller's (the item's base.use: items.gd)
		used.emit(inventory.remove(c.tab, c.index, 1))


# The first worn thing's slot, in the paper doll's order, that takes the gem; "" none does.
func _gem_taker(gem: Dictionary) -> String:
	for slot in inventory.slots():
		if inventory.equipped.has(slot) and inventory.why_not_gem(inventory.equipped[slot], gem) == "":
			return slot
	return ""


func _take_gem(c: ItemCell, socket := -1) -> void:
	if Rules.flag("inventory.unsocket_in_bag", true):
		inventory.take_gem(instance_of(c), socket if inventory.held(instance_of(c), socket) > 0 else -1)


# Whether the thing takes the gem let go on it. A taken socket's gem comes out free, so that needs the same rule.
func _takes(thing: Dictionary, gem: Dictionary, socket := -1) -> bool:
	return inventory.why_not_gem(thing, gem, Rules.flag("inventory.unsocket_in_bag", true), socket) == ""


func _can_put(from: ItemCell, to: ItemCell, socket := -1) -> bool:
	var inst := instance_of(from)
	if inst.is_empty() or from == to:
		return false
	if from.slot == "" and _takes(instance_of(to), inst, socket):
		return true
	if to.slot != "":
		return inventory.can_equip(inst, to.slot)
	if from.slot != "":
		# a worn item onto a cell of its own tab: a free one, or one whose item may take its place
		if inventory.tab_of(inst) != to.tab:
			return false
		var there := instance_of(to)
		return there.is_empty() or inventory.can_equip(there, from.slot)
	return from.tab == to.tab


func _put(from: ItemCell, to: ItemCell, socket := -1) -> void:
	if not _can_put(from, to, socket):
		return
	if from.slot == "" and _takes(instance_of(to), instance_of(from), socket):
		inventory.put_gem(instance_of(to), from.tab, from.index, true, socket)
	elif to.slot != "":
		if from.slot != "":
			# from one slot to another (a ring to the other finger): through the bag
			var inst: Dictionary = inventory.take_off(from.slot)
			if not inventory.equip(inst, to.slot):
				inventory.equip(inst, from.slot)
		else:
			inventory.equip_from(from.tab, from.index, to.slot)
	elif from.slot != "":
		if instance_of(to).is_empty():
			inventory.unequip(from.slot, to.index)
		else:
			inventory.equip_from(to.tab, to.index, from.slot)
	else:
		inventory.move(from.tab, from.index, to.index)


# An item let go outside the panel leaves the inventory: the caller puts it on the ground.
func _can_drop_data(_at: Vector2, data: Variant) -> bool:
	return visible and data is Dictionary and data.has("inventory_cell")


func _drop_data(_at: Vector2, data: Variant) -> void:
	var c: ItemCell = data.inventory_cell
	var out: Dictionary = inventory.take_off(c.slot) if c.slot != "" else inventory.remove(c.tab, c.index)
	if not out.is_empty():
		dropped.emit(out)


# ---- the tooltip ----

func _make_tip() -> void:
	var made := _new_tip()
	_tip = made[0]
	_tip_box = made[1]
	made = _new_tip()
	_tip_worn = made[0]
	_tip_worn_box = made[1]
	_tip_colors = GameText.font_colors(storage)
	# the comparison's own texts (string list UIToolTips), read once here
	for label in COMPARE_LABELS:
		_compare_texts[label] = GameText.plain(String(storage.text(TEXT_TOOLTIPS, label)), {"female": bool(hero.get("female", false))})


func _new_tip() -> Array:
	var tip := PanelContainer.new()
	tip.visible = false
	tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip.z_index = 10
	var sb: StyleBox = dlg.tiled_stylebox(TOOLTIP_STYLE)
	if sb == null:
		var flat := StyleBoxFlat.new()       # ours, when DefaultTooltip is not an NSlice style
		flat.bg_color = Color(0.04, 0.035, 0.03, 0.96)
		flat.border_color = Color(0.45, 0.38, 0.28)
		flat.set_border_width_all(2)
		sb = flat
	sb.content_margin_left = TIP_MARGIN
	sb.content_margin_right = TIP_MARGIN
	sb.content_margin_top = TIP_MARGIN
	sb.content_margin_bottom = TIP_MARGIN
	tip.add_theme_stylebox_override("panel", sb)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 2)
	tip.add_child(box)
	add_child(tip)
	return [tip, box]


# The tooltip lines of an instance (items.tooltip), kept; null when they are not read yet and
# the storage may not be read now.
func _lines_of(inst: Dictionary):
	if _tip_lines.has(inst):
		return _tip_lines[inst]
	if _storage_busy():
		return null
	var lines: Array = items.tooltip(inst)
	_tip_lines[inst] = lines
	return lines


func _hide_tip() -> void:
	_tip.visible = false
	if _tip_worn != null:
		_tip_worn.visible = false


# The lines of items.tooltip (the game's texts in the game's order, values filled in), each a
# text drawn with the game's markup by GameText.fill. Beside the hovered cell, inside the screen.
# A thing of the bag that may be worn is shown against the worn one it would take the place of:
# that one's own tooltip beside it under the game's heading (UIToolTips "Equipped": "Na
# wyposażeniu"), and under the hovered thing's lines what it would change, by the game's names
# (UIToolTips "ComparisonDamage", "ComparisonDamageReduction").
# OURS: the numbers of that comparison (the weapon's damage a second and the piece's armour,
# the hovered one's less the worn one's; the game counts the whole hero's numbers in its code),
# their colours, and which worn thing is meant (the first taken slot the thing fits).
func _show_tip(c: Control) -> void:
	var inst := instance_of(c)
	if inst.is_empty():
		_hide_tip()
		return
	var k := size.y / UiDialog.DESIGN.y if size.y > 0 else 1.0
	var worn := {}
	if COMPARE_WORN and not (c in _slot_cells.values()):
		for slot in inventory.slots_for(inst):
			if worn.is_empty() and inventory.equipped.has(slot):
				worn = inventory.equipped[slot]
	# The tooltip's lines are read from the storage (items.gd), which is not to be read beside
	# the game's worker: they are read ahead when the screen is filled (refresh) and kept, so
	# the tooltip shows at once also while the worker streams the world; lines not read yet
	# wait a frame at a time for the worker.
	if _lines_of(inst) == null or (not worn.is_empty() and _lines_of(worn) == null):
		get_tree().process_frame.connect(_show_tip_later.bind(c), CONNECT_ONE_SHOT)
		return
	# a worn thing has the game's heading over it also by itself (seen on pictures of the game)
	var heading := String(_compare_texts.get("Equipped", "")) if (c as ItemCell).slot != "" else ""
	_fill_tip(_tip_box, inst, k, heading, (_compare_lines(inst, worn) if not worn.is_empty() else []) + _gem_hints(inst) + _told_of(inst))
	_tip.visible = true
	_tip.reset_size()
	_tip_worn.visible = not worn.is_empty()
	if not worn.is_empty():
		_fill_tip(_tip_worn_box, worn, k, String(_compare_texts.get("Equipped", "")), [])
		_tip_worn.reset_size()
	_place_tip.call_deferred(c)


# What wearing `inst` in place of `worn` would change: [[text, colour]].
func _compare_lines(inst: Dictionary, worn: Dictionary) -> Array:
	var out := []
	var pairs := [["ComparisonDamage", _dps_of(inst) - _dps_of(worn), 1], ["ComparisonDamageReduction", float(_armor_of(inst) - _armor_of(worn)), 0]]
	for p in pairs:
		var by: float = p[1]
		if is_zero_approx(by) or String(_compare_texts.get(p[0], "")) == "":
			continue
		var number := ("%+.*f" % [int(p[2]), by]).replace(".", ",")
		out.append(["%s: %s" % [_compare_texts[p[0]], number], COMPARE_BETTER if by > 0.0 else COMPARE_WORSE])
	return out


# What the mouse does with gems here, told under the thing: the game's words (UIToolTips "QuickSocket",
# "SocketSwap", "Jeweler_Unsocket"), the keys OURS. Before them a worn word that does not work ("RuneInactive").
func _gem_hints(inst: Dictionary) -> Array:
	var out := []
	var own: Dictionary = Runes.word(items, inst)
	if not own.condition.is_empty() and inventory.equipped.values().any(func(w): return is_same(w, inst)):
		for w in inventory.rune_words():
			if not w.active and is_same(w.condition, own.condition) and is_same(w.effect, own.effect):
				out.append([GameText.plain(String(_compare_texts.get("RuneInactive", "")).replace("{s1}", w.condition.name + w.effect.name)), COMPARE_WORSE])
				break
	if _gem_taker(inst) == "" and inventory.equipped.values().any(func(w): return _takes(w, inst)):
		out.append(["%s: %s" % [Rules.text("inventory.key_swap", "Przeciągnij"), _compare_texts.get("SocketSwap", "")], TIP_COLOR])
	if _gem_taker(inst) != "":
		out.append(["%s: %s" % [Rules.text("inventory.key_socket", "PPM"), _compare_texts.get("QuickSocket", "")], TIP_COLOR])
	if Rules.flag("inventory.unsocket_in_bag", true) and (inst.get("gems", []) as Array).any(func(g): return int(g) > 0):
		out.append(["%s: %s" % [Rules.text("inventory.key_unsocket", "Ctrl + PPM"), _compare_texts.get("Jeweler_Unsocket", "")], TIP_COLOR])
	return out


func _dps_of(inst: Dictionary) -> float:
	var base: Dictionary = inst.get("base", {})
	return (float(base.get("damage_min", 0.0)) + float(base.get("damage_max", 0.0))) * 0.5 * float(base.get("speed", 1.0))


func _armor_of(inst: Dictionary) -> int:
	return int((inst.get("base", {}) as Dictionary).get("armor", 0))


func _fill_tip(box: VBoxContainer, inst: Dictionary, k: float, heading: String, more: Array) -> void:
	_clear_tip(box)
	var lines: Array = []
	if heading != "":
		lines.append({"kind": "heading", "text": heading})
		lines.append({"kind": "separator"})
	var own = _lines_of(inst)
	lines.append_array(own if own != null else [])
	if not more.is_empty():
		lines.append({"kind": "separator"})
		for m in more:
			lines.append({"kind": "compare", "text": m[0], "color": m[1]})
	_write_tip(box, lines, k, int(inst.get("quality", 0)))


static func _clear_tip(box: VBoxContainer) -> void:
	for ch in box.get_children():
		box.remove_child(ch)
		ch.queue_free()


func _write_tip(box: VBoxContainer, lines: Array, k: float, quality: int) -> void:
	var f := dlg.font(FONT)
	var colors: Dictionary = _tip_colors
	var busy := _storage_busy()
	for line in lines:
		var kind := String(line.get("kind", ""))
		if kind == "separator":
			var gap := Control.new()
			gap.custom_minimum_size = Vector2(0, 10 * k)
			gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.add_child(gap)
			continue
		var r := RichTextLabel.new()
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.fit_content = true
		r.scroll_active = false
		r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		r.custom_minimum_size = Vector2(TIP_WIDTH * k, 0)
		var fs := roundi((TIP_NAME_SIZE if kind == "name" else TIP_TEXT_SIZE) * k)
		for key in ["normal_font", "bold_font", "italics_font", "bold_italics_font"]:
			if f != null:
				r.add_theme_font_override(key, f)
			r.add_theme_font_size_override(key + "_size", fs)
		var col: Color = LINE_COLORS.get(kind, TIP_COLOR)
		if kind == "name":
			col = _quality_color(quality)
		elif kind == "compare":
			col = line.color
		r.add_theme_color_override("default_color", col)
		GameText.fill(r, String(line.get("markup", line.get("text", ""))), {
			"colors": colors,
			# a picture inside a line is read from the storage: left out beside the worker
			"icon": func(n: String): return null if busy else dlg.image(GameText.token_hash(n, false)),
			"icon_height": float(fs),
		})
		box.add_child(r)


# The hovered thing's tooltip to the left of its cell (to the right when there is no room), the
# worn one's to the left of that. As seen on pictures of the game: left of the bag's first column and of
# the doll's left column, over the panel; its top level with the cell, moved up to end inside the window; the worn
# thing's further left, their tops level. HYPOTHESIS that it is the same for the bag's last column and the
# doll's right one. What the record's eTooltipAlignHorizontal / Vertical (5, 5; 5, 1) mean no file says.
func _place_tip(c: Control) -> void:
	if not is_instance_valid(c) or not _tip.visible:
		return
	_tip.reset_size()
	var at: Rect2 = c.get_global_rect()
	var mine: Rect2 = get_global_rect()
	var p := Vector2(at.position.x - _tip.size.x - 12, at.position.y)
	if p.x < mine.position.x:
		p.x = at.end.x + 12
	p.y = clampf(p.y, mine.position.y + 8, maxf(mine.position.y + 8, mine.end.y - _tip.size.y - 8))
	_tip.global_position = p
	if _tip_worn.visible:
		_tip_worn.reset_size()
		var q := Vector2(p.x - _tip_worn.size.x - 8, p.y)
		if q.x < mine.position.x:
			q.x = p.x + _tip.size.x + 8
		q.y = clampf(q.y, mine.position.y + 8, maxf(mine.position.y + 8, mine.end.y - _tip_worn.size.y - 8))
		_tip_worn.global_position = q


# ---- the hero's model ----

# Ours, all of it, and used only until the game's own view stands (the world PaperDoll_<class>,
# _doll_room) or without one: the camera's angle of view, the room left round the model, the light, how
# far a drag of one design pixel turns the model, and the way the model faces at rest.
static var MODEL_FOV: float = Rules.num("inventory.model_fov", 30.0)
static var MODEL_ROOM: float = Rules.num("inventory.model_room", 1.12)
static var MODEL_LIGHT: Color = _rule_color("inventory.model_light", "fff0db")
static var MODEL_AMBIENT: Color = _rule_color("inventory.model_ambient", "6b6b75")
static var MODEL_DRAG: float = Rules.num("inventory.model_drag", 0.012)
static var MODEL_REST_TURN: float = Rules.num("inventory.model_rest_turn", 0.0)
static var MODEL_LIGHT_PITCH: float = Rules.num("inventory.model_light_pitch", -35.0)
static var MODEL_LIGHT_YAW: float = Rules.num("inventory.model_light_yaw", 60.0)
static var MODEL_ABOVE_WEAPONS: bool = Rules.flag("inventory.model_above_weapons", true)
const MODEL_CLIP := "idle"                   # hero.gd's name of the standing clip, played by the panel's model
const BODY_NAME := "HeroBody"                # hero_body.gd assemble: the name of the body it makes
const MODEL_SPOT_ACTOR := "MrHardpoint"      # the record name of the actor a scene marks a spot with

## The model the doll shows: the hero's own (hero.gd's `model`; its own transform is not kept). The screen shows a copy made each time it opens, so what the hero wears then is
## what is seen; call again after the hero is dressed anew while the screen is open. null: none.
func set_model(source: Node3D) -> void:
	_model_source = weakref(source) if source != null else null
	_pose_ask()
	if visible:
		_show_model()


func _show_model() -> void:
	var host := _node(MODEL_HOST)
	var source: Node3D = _model_source.get_ref() if _model_source != null else null
	if host == null or source == null:
		if _model_view != null:
			_model_view.visible = false
			_room_on(false)
		return
	if _model_view == null:
		_model_view = SubViewportContainer.new()
		_model_view.stretch = true
		# a drag over the model turns it (ClassBackground is the record's drag target: onDrag);
		# the slots over it keep their own mouse
		_model_view.mouse_filter = Control.MOUSE_FILTER_PASS
		_model_view.gui_input.connect(_model_input)
		host.add_child(_model_view)
		_model_port = SubViewport.new()
		_model_port.own_world_3d = true
		_model_port.transparent_bg = true
		_model_port.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
		_model_view.add_child(_model_port)
		var env := Environment.new()
		env.background_mode = Environment.BG_CLEAR_COLOR
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = MODEL_AMBIENT
		_model_camera = Camera3D.new()
		_model_camera.environment = env
		_model_camera.fov = MODEL_FOV
		_model_port.add_child(_model_camera)
		var sun := DirectionalLight3D.new()
		sun.light_color = MODEL_LIGHT
		sun.rotation = Vector3(deg_to_rad(MODEL_LIGHT_PITCH), deg_to_rad(MODEL_LIGHT_YAW), 0.0)
		_model_port.add_child(sun)
		_model_pivot = Node3D.new()
		_model_port.add_child(_model_pivot)
	for old in _model_pivot.get_children():
		_model_pivot.remove_child(old)
		old.queue_free()
	# A model as it is built stands Y up and faces +X (hero_body.gd assemble); the scene turns
	# it into its own Z up space by the node's transform (scenes.gd: up.affine_inverse()), which
	# the copy below does not keep, so it stands in the view's Y up world as built.
	var stand := Node3D.new()
	_model_pivot.add_child(stand)
	var copy := source.duplicate() as Node3D
	if copy == null:
		_model_view.visible = false
		return
	# The play's hero holds its body under a node of its own, and the body's transform there is
	# the scene's turn undone (scenes.gd: parts.transform = up.affine_inverse()): the copy is
	# turned so that the body itself (hero_body.gd's node BODY_NAME) stands as built.
	var to_body := Transform3D.IDENTITY
	var at: Node = copy.find_child(BODY_NAME, true, false) if copy.name != BODY_NAME else null
	while at != null and at != copy:
		if at is Node3D:
			to_body = (at as Node3D).transform * to_body
		at = at.get_parent()
	copy.transform = Transform3D(to_body.basis.orthonormalized().inverse(), Vector3.ZERO)
	copy.visible = true
	stand.add_child(copy)
	own_clips(source, copy)
	own_parts(source, copy)
	_pose_ask()                              # when the hero had no marked body yet as he was given
	if DOLL_SHEATHED:
		InventoryLookScript.sheathe(copy, true)
	_pose_model(0.0)
	_model_view.visible = true
	_model_turn = MODEL_REST_TURN
	_turn_model()
	_room_on(true)
	_frame_model()


## The copy's parts made to follow its own body. Node.duplicate() copies no plain variables, so the
## copy's followers (pose_follower.gd: each piece of clothing has a skeleton of its own) had nobody to follow
## and the clothes stayed as they were at the copying, sleeves beside the arms; and its cloth
## (cloth_modifier.gd) had no cloth.
static func own_parts(source: Node3D, copy: Node3D) -> void:
	var skels := copy.find_children("*", "Skeleton3D", true, false)
	if skels.is_empty():
		return
	for f in copy.find_children("*", "Node", true, false):
		if f.get_script() == PoseFollowerScript and f.source == null:
			var own := f.get_parent().find_children("*", "Skeleton3D", true, false)
			if not own.is_empty() and own[0] != skels[0]:
				f.setup(skels[0], own[0])
	var theirs := source.find_children("*", "SkeletonModifier3D", true, false).filter(func(m): return m.get_script() == ClothModifierScript)
	var mine := copy.find_children("*", "SkeletonModifier3D", true, false).filter(func(m): return m.get_script() == ClothModifierScript)
	if theirs.size() == mine.size():
		for i in mine.size():
			for v in ["cloth", "gravity", "drag", "iterations", "stiffness", "actor_tracking", "_bone_of",
					"lost", "wind", "terms", "own_wind", "gusts", "world_wind", "light", "lift", "blast", "_base", "_now"]:
				mine[i].set(v, theirs[i].get(v))


# The doll's own way of standing: the clip the hero's animation sets give for the key AnimKey_PaperDoll
# (ActorDefinition.arAnimSets[], the first that has it; ptPowerEntryList[].snoPower -> snoAnim, or
# snoFemaleOverrideAnim when that is the clip made for this body: AnimationDefinition.snoAppearance).
# Read and built once for a body, on the game's worker, when the hero's model is given; until then, and
# where the records give none, the model plays the hero's own standing clip.
# OURS, after the game's picture (the hands empty): what he holds hangs on its sheath's place in this
# window (rule inventory.doll_sheathed); that the hero is drawn so with every weapon is a HYPOTHESIS.
const POSE_KEY := "AnimKey_PaperDoll"
const POSE_BLEND := 0.2                      # ours: seconds from the standing clip to the doll's, when it comes to an open window
const InventoryLookScript = preload("res://viewer/inventory_look.gd")
const PoseFollowerScript = preload("res://viewer/pose_follower.gd")
const ClothModifierScript = preload("res://viewer/cloth_modifier.gd")
const ClipAnimScript = preload("res://viewer/clip_anim.gd")
static var DOLL_SHEATHED: bool = Rules.flag("inventory.doll_sheathed", true)
static var _poses := {}                      # a body's base appearance -> its Animation (tracks on "S:<bone>"), null: none
var _pose_asked := -1


# The appearance of the body's base part (inventory_look.gd and hero_body.gd mark each part with it).
static func _base_of(model: Node) -> int:
	for n in model.find_children("*", "Node3D", true, false):
		if n.has_meta("part_key"):
			return int(String(n.get_meta("part_key")))
	return -1


func _pose_ask() -> void:
	var source: Node3D = _model_source.get_ref() if _model_source != null else null
	var run := _worker()
	if source == null or not run.is_valid():
		return
	var app := _base_of(source)
	if app <= 0 or _poses.has(app) or _pose_asked == app:
		return
	var skels := source.find_children("*", "Skeleton3D", true, false)
	if skels.is_empty():
		return
	var bones: Dictionary = ClipAnimScript.bones_of(skels[0])
	var st = storage
	var cls := int(inventory.class_sno)
	_pose_asked = app
	var work := func(): return read_pose(st, cls, app, bones)
	var done := func(anim):
		_poses[app] = anim
		if is_instance_valid(self):
			_pose_asked = -1
			if visible:
				_pose_model(POSE_BLEND)
	if not run.call(work, done):
		_pose_asked = -1
		get_tree().create_timer(READ_AHEAD_GAP).timeout.connect(_pose_ask)   # the worker is at something else


## On the worker: the doll's clip for the body of that base appearance, or null.
static func read_pose(st, class_sno: int, app: int, bones: Dictionary) -> Animation:
	var cls = JSON.parse_string(st.record_json(class_sno))
	for who in ["snoActorMale", "snoActorFemale"]:
		var actor = JSON.parse_string(st.record_json(_pose_sno(cls, who)))
		if _pose_sno(actor, "snoAppearance") != app:
			continue
		for named in actor.get("arAnimSets", []):
			var anims = JSON.parse_string(st.record_json(_pose_sno({"set": named}, "set")))
			for e in (anims.get("ptPowerEntryList", []) if anims is Dictionary and anims.get("ptPowerEntryList") is Array else []):
				if not (e is Dictionary and e.get("snoPower") is Dictionary and String(e.snoPower.get("name", "")) == POSE_KEY):
					continue
				var id := _pose_sno(e, "snoAnim")
				var other := _pose_sno(e, "snoFemaleOverrideAnim")
				if other > 0 and _pose_sno(JSON.parse_string(st.record_json(other)), "snoAppearance") == app:
					id = other
				var clip: Dictionary = st.animation_clip(id, app) if id > 0 else {}
				if clip.is_empty():
					return null
				var anim: Animation = ClipAnimScript.build_for(clip, NodePath("S"), bones)[0]
				anim.loop_mode = Animation.LOOP_LINEAR
				print("inventory: the doll of body %d stands in clip %d (%s), %.1f s" % [app, id, String((named as Dictionary).get("name", "")), anim.length])
				return anim
	return null


static func _pose_sno(rec, field: String) -> int:
	var v = rec.get(field) if rec is Dictionary else null
	return int(v.get("sno", 0)) if v is Dictionary else 0


# The doll's clip put on the model shown, when it is read.
func _pose_model(blend: float) -> void:
	if _model_pivot == null:
		return
	var anim = _poses.get(_base_of(_model_pivot))
	var skels := _model_pivot.find_children("*", "Skeleton3D", true, false)
	if anim == null or skels.is_empty():
		return
	var players := _model_pivot.find_children("*", "AnimationPlayer", true, false)
	var player: AnimationPlayer = players[0] if not players.is_empty() else null
	if player == null:
		player = AnimationPlayer.new()
		_model_pivot.get_child(0).add_child(player)
	var base: Node = player.get_node_or_null(player.root_node)
	if base == null or not base.is_ancestor_of(skels[0]):
		return
	if not player.has_animation_library(""):
		player.add_animation_library("", AnimationLibrary.new())
	var lib := player.get_animation_library("")
	if not lib.has_animation(POSE_KEY):
		var own: Animation = anim.duplicate()
		var at := String(base.get_path_to(skels[0]))
		for t in own.get_track_count():
			own.track_set_path(t, NodePath("%s:%s" % [at, own.track_get_path(t).get_concatenated_subnames()]))
		lib.add_animation(POSE_KEY, own)
	player.play(POSE_KEY, blend)
	if blend <= 0.0:
		player.advance(0.0)                  # the pose stands before the cloth takes its first place from it
		_calm_cloth()


# The model's cloth starts anew from the pose as it is: a move into another world is not a move of the hero.
func _calm_cloth() -> void:
	for m in _model_pivot.find_children("*", "SkeletonModifier3D", true, false):
		if m.get_script() == ClothModifierScript:
			m.reset()


# The view's place: the whole of ClassBackground with the game's camera (so the feet stand between the
# weapon slots, as on pictures of the game). With our own camera, ours: from its top down to the
# weapons' row, so the hero stands above the weapon slots and not behind them.
func _size_model() -> void:
	var host := _model_view.get_parent() as Control
	var area := host.size
	var by_game: bool = _doll_view != null and not (_doll_view as Dictionary).is_empty()
	for g in ([GROUP_ARSENAL, GROUP_ARSENAL_RANGED, GROUP_ARMS[0]] if MODEL_ABOVE_WEAPONS and not by_game else []):
		var row := _node(g)
		if row != null and row.visible and row.get_parent() is Control:
			var foot := (row.get_parent() as Control).position.y + row.position.y
			if foot > 1.0 and foot < area.y:
				area.y = foot
			break
	if _model_view.size != area or _model_view.position != Vector2.ZERO:
		_model_view.position = Vector2.ZERO
		_model_view.size = area
		_frame_model()
	if _room != null:
		_room.position = Vector2.ZERO
		_room.size = area


# The game's world of the doll itself: its scene (a canvas behind the hero and the lamps round him) and
# its weather, shown by the scene viewer as a backdrop (as the menu's and the wardrobe's). It is read
# on the game's worker, once, after the panel is open; the model then moves from our view into it.
# The lamps shine as in every scene of the play (scenes.gd _light), times DOLL_LAMPS, ours; with a cutscene's
# measure, by the weather's exposure (4), they burnt the canvas white against the game's picture. OURS: whether it is shown (rule inventory.doll_world).
static var DOLL_WORLD: bool = Rules.flag("inventory.doll_world", true)
static var DOLL_LAMPS: float = Rules.num("inventory.doll_lamps", 1.0)
const WeatherScript = preload("res://viewer/weather.gd")
var _room: Control = null                    # scenes.tscn as a backdrop
var _room_world: Node3D = null               # its world, once it stands
var _room_fogs := {}


func _doll_room() -> void:
	if _room != null or not DOLL_WORLD or _model_view == null or not (_doll_view is Dictionary) or int((_doll_view as Dictionary).get("scene", 0)) <= 0:
		return
	var g := get_node_or_null("/root/Game") if is_inside_tree() else null
	if g == null or not bool(g.get("is_open")) or not bool(g.get("has_definitions")) or g.get("storage") != storage:
		return
	_room = load("res://viewer/scenes.tscn").instantiate()
	_room.backdrop = {"scene": int(_doll_view.scene), "camera": _doll_view.camera, "fov": float(_doll_view.fov)}
	_room.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_room.modulate.a = 0.0                   # nothing of it is seen before it stands
	_room.backdrop_ready.connect(_on_doll_room, CONNECT_ONE_SHOT)
	var host := _model_view.get_parent()
	host.add_child(_room)
	host.move_child(_room, _model_view.get_index())
	_size_model()


# Shown at once, the new world stopped the picture for 0.2 to 0.3 s: its shaders, meshes and pictures all go
# to the graphics card with the first frame that draws them. So it is first drawn unseen (behind the model as it
# stands), its lamps from the start and its models one kind (one mesh) a frame, and the hero moves
# into it when all of it has been drawn. OURS: how many kinds a frame, the rule inventory.doll_kinds_per_frame
# (0: all at once).
static var DOLL_KINDS: int = Rules.whole("inventory.doll_kinds_per_frame", 1)


func _on_doll_room(w: Node3D) -> void:
	var weather: Dictionary = _doll_view.get("weather", {})
	if not weather.is_empty():
		var world_exposure: float = _room.lamps.exposure_now      # (the play's effects shine by it: the room's is not theirs)
		WeatherScript.apply(_room, weather, _room_fogs)
		_room.lamps.exposure_now = world_exposure
	else:
		_room.sun.visible = false
	# (the room's lamps are lit in the frames after this one, by their exposure: the rule's share is laid on that)
	if DOLL_LAMPS != 1.0:
		var world_exposure: float = _room.lamps.exposure_now
		_room.lamps.set_weather(_room.lamps.exposure + log(maxf(DOLL_LAMPS, 0.001)) / log(2.0), -1.0)
		_room.lamps.exposure_now = world_exposure
	_room.viewport.scaling_3d_scale = 1.0    # ours: a small picture, at its whole size on every machine
	if DOLL_KINDS > 0:
		var kinds := {}
		for n in w.find_children("*", "GeometryInstance3D", true, false):
			if (n as GeometryInstance3D).visible:
				var kind = (n as MeshInstance3D).mesh if n is MeshInstance3D else ((n as MultiMeshInstance3D).multimesh.mesh if n is MultiMeshInstance3D and (n as MultiMeshInstance3D).multimesh != null else n)
				if not kinds.has(kind):
					kinds[kind] = []
				kinds[kind].append(n)
				(n as GeometryInstance3D).visible = false
		var mode: int = _room.viewport.render_target_update_mode
		_room.viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS   # drawn though nothing of it is seen
		var shown := 0
		await get_tree().process_frame
		for kind in kinds:
			if not is_inside_tree() or not is_instance_valid(w):
				if is_instance_valid(_room.get("viewport")):
					_room.viewport.render_target_update_mode = mode
				return
			for n in kinds[kind]:
				if is_instance_valid(n):
					n.visible = true
			shown += 1
			if shown % DOLL_KINDS == 0:
				await get_tree().process_frame
		if is_inside_tree():
			await get_tree().process_frame
		if not is_inside_tree() or not is_instance_valid(w):
			return
		_room.viewport.render_target_update_mode = mode
	_room_world = w
	_model_port.remove_child(_model_pivot)
	w.add_child(_model_pivot)
	_model_port.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_model_view.self_modulate.a = 0.0        # it stays for the mouse
	_room.modulate.a = 1.0
	_turn_model()
	_calm_cloth()
	_room_on(visible and _model_view.visible)


# A room not seen is neither drawn nor run.
func _room_on(on: bool) -> void:
	if _room != null and _room_world != null:
		_room.visible = on
		_room.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED


# The model as the player turned it: in our view about Y; in the game's world on the hero's spot,
# about its Z, the Y-up model turned back by the world's own turn.
func _turn_model() -> void:
	if _room_world != null:
		_model_pivot.transform = Transform3D(Basis(Vector3(0, 0, 1), _model_turn), _doll_view.spot) * Transform3D(_room_world.transform.basis.inverse(), Vector3.ZERO)
	else:
		_model_pivot.transform = Transform3D(Basis(Vector3.UP, _model_turn), Vector3.ZERO)


# The game's own view of the doll, from the class's paper doll world:
#   PlayerClassDefinition.snoInventoryUIWorld -> WorldDefinition.ptServerData[0].ptSceneChunks[0]
#   -> SceneDefinition.arLayers[].snoLayerMarkerset -> tMarkerSet:
#     the hero's spot: the marker of the actor MrHardpoint (the barbarian's: -3.73, 0, 0);
#     the camera: a marker with MarkerCameraData (the barbarian's: 4.25, -0.03, 1.37, turned to
#     face -X and 2.8 degrees down; aFOV 0.2618 = 15 degrees): 7.98 m before the hero, looking
#     at his middle, 2.1 m of height in view.
# HYPOTHESES: which camera (the scene has four; the first that the class record does not name
# for something else: szWardrobeSnapshotCameraName is one of them); aFOV as the height's angle;
# a camera looks along its own +X.
# Returns {"at": the camera from the hero's spot, "look": its direction, "fov": degrees}, in
# the view's Y up space, and for _doll_room "scene", "spot" and "camera" (x, y, z, qx, qy, qz, qw) in the
# scene's and "weather" (WorldDefinition.tEnvironment.snoWeather, weather.gd read); {} when the
# records give none.
var _doll_view = null
var _frame_again := false


var _refresh_again := false
func _refresh_later() -> void:
	_refresh_again = false
	refresh()


func _show_tip_later(c: Control) -> void:
	if is_instance_valid(c) and _hover == c and visible:
		_show_tip(c)


func _frame_model_again() -> void:
	_frame_again = false
	_frame_model()


## For checks: opens the screen at every main page in turn and saves a picture of each as
## <prefix>_page_<screen>.png (a page is waited for while the worker builds and fills it).
func picture_pages(prefix: String, wait_frames := 1800, bought_level := 0) -> void:
	if main_tabs == null or not is_inside_tree():
		return
	for t in main_tabs.tabs:
		var screen := String(t.screen)
		open()
		show_main(screen)
		var waited := 0
		while screen != MAIN_SCREEN and not elsewhere.has(screen) and not _pages.has(screen) and not _failed.has(screen) and waited < wait_frames:
			await get_tree().process_frame
			waited += 1
		# and for what the page reads once shown (its tree, its tabs)
		var page = _pages.get(screen)
		while page != null and not page.shown_all() and waited < wait_frames:
			await get_tree().process_frame
			waited += 1
		for i in 150:
			await get_tree().process_frame
		var path := "%s_page_%s.png" % [prefix, screen]
		get_viewport().get_texture().get_image().save_png(path)
		print("inventory: page %s pictured after %d frames: %s" % [screen, waited, path])
		# the class's tree once more with what the hero can buy bought (up to three ranks), then
		# given back: the picture's hero is left as he was
		if page != null and page.tree != null and page.plan_count() == 0 and skills != null and skills.ready():
			var bought: Array = []
			# at the level asked for (a hero of the first level has no points), put back after
			var own_level := int(skills.level)
			if bought_level > 0:
				skills.level = bought_level
			for n in page.tree.nodes:
				if bought.size() >= 3:
					break
				if int(n.get("id", 0)) != 0 and int(n.kind) == 0 and skills.can_buy(int(n.id)) == "" and skills.buy(int(n.id)):
					bought.append(int(n.id))
			for i in 30:
				await get_tree().process_frame
			var bought_path := "%s_page_%s_bought.png" % [prefix, screen]
			get_viewport().get_texture().get_image().save_png(bought_path)
			print("inventory: page %s with %d ranks bought (%s), points left %d: %s" % [screen, bought.size(), str(bought), int(skills.points_left()), bought_path])
			bought.reverse()
			for id in bought:
				skills.refund(id)
			# a real click of the mouse on a node he can buy: left buys a rank, right gives it back
			for c in page.tree.get_children():
				if not c.has_meta("node"):
					continue
				var n: Dictionary = page.tree.nodes[int(c.get_meta("node"))]
				var at: Vector2 = (c as Control).get_global_transform_with_canvas() * ((c as Control).size / 2.0)
				if int(n.get("id", 0)) == 0 or skills.can_buy(int(n.id)) != "" or not get_viewport().get_visible_rect().has_point(at):
					continue
				var seen: Array = []
				for button in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
					for down in [true, false]:
						var ev := InputEventMouseButton.new()
						ev.button_index = button
						ev.pressed = down
						ev.position = at
						ev.global_position = at
						Input.parse_input_event(ev)
						for i in 4:
							await get_tree().process_frame
					seen.append(int(skills.rank_of(int(n.id))))
				print("inventory: mouse on node %d at %s: rank after left click %d, after right click %d" % [int(n.id), str(at.round()), seen[0], seen[1]])
				break
			await _check_assign(page, "%s_page_%s_assign.png" % [prefix, screen])
			await _check_paragon(page, "%s_page_%s_paragon" % [prefix, screen])
			skills.level = own_level
	show_main(MAIN_SCREEN)
	close()


# The paragon tab clicked with the mouse at the level it opens at, with ten points: the board shown;
# a node beside the start clicked with the left button and with the right; then the way to the gate
# unlocked and a board attached there, for a picture. All of it is put back after.
func _check_paragon(page, prefix: String) -> void:
	var press := func(at: Vector2, button: int):
		for down in [true, false]:
			var ev := InputEventMouseButton.new()
			ev.button_index = button
			ev.pressed = down
			ev.position = at
			ev.global_position = at
			Input.parse_input_event(ev)
			for i in 4:
				await get_tree().process_frame
	var picture := func(name: String):
		for i in 10:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("%s%s.png" % [prefix, name])
	var tab := page.panel.find_child(page.TAB_PARAGON, true, false) as Control
	if tab == null:
		print("inventory: paragon: no tab")
		return
	var at: Vector2 = tab.get_global_transform_with_canvas() * (tab.size / 2.0)
	var own_level := int(skills.level)
	await press.call(at, MOUSE_BUTTON_LEFT)
	if own_level < page.PARAGON_LEVEL:
		print("inventory: paragon: at level %d the tab opens nothing: %s" % [own_level, str(page.board == null and not page._paragon_reading)])
	skills.level = page.PARAGON_LEVEL
	await press.call(at, MOUSE_BUTTON_LEFT)
	for i in 1200:
		if page._on_paragon:
			break
		await get_tree().process_frame
	if not page._on_paragon:
		print("inventory: paragon: the tab at %s opened no board" % str(at))
		return
	var had := int(paragon.paragon_level)
	var held: Dictionary = paragon.to_save()
	print("inventory: paragon: at the start %d boards, nodes %s, part %s" % [paragon.attached.size(), str(paragon.owned.keys()), JSON.stringify(held)])
	paragon.paragon_level = had + 10
	await picture.call("")
	var node: Vector2i = paragon.joined(paragon.start_place())[0]
	var seen: Array = []
	for button in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		await press.call(page.board.get_global_transform_with_canvas() * page.board.rect_of(node).get_center(), button)
		seen.append(paragon.owned.has(node))
	print("inventory: paragon: view %s, node %s unlocked after left click %s, after right click %s, points left %d" % [str(page.board.get_global_rect()), str(node), str(seen[0]), str(seen[1]), int(paragon.points_left())])
	paragon.paragon_level = had + 200
	var gate: Vector2i = paragon.gate_place(Vector2i.ZERO, Vector2i(0, -1))
	for turn in 60:                          # up from the start, whatever can be unlocked nearest the gate
		var best = null
		for p in paragon.owned:
			for q in paragon.joined(p):
				if paragon.can_buy(q) == "" and (best == null or Vector2(q).distance_to(Vector2(gate)) < Vector2(best).distance_to(Vector2(gate))):
					best = q
		if best == null or paragon.owned.has(gate):
			break
		paragon.buy(best)
	await picture.call("_gate")
	# the window of the boards by the mouse: the gate, the second board, its preview turned once, attached
	var on_page := func(b: Control): return b.get_global_transform_with_canvas() * (b.size / 2.0)
	var click := func(top: Control, n: String):
		var b := top.find_child(n, true, false) as Control
		if b == null or not b.is_visible_in_tree():
			print("inventory: paragon: no button %s" % n)
			return
		await press.call(on_page.call(b), MOUSE_BUTTON_LEFT)
	page.board.centre_on(gate)
	await press.call(page.board.get_global_transform_with_canvas() * page.board.rect_of(gate).get_center(), MOUSE_BUTTON_LEFT)
	for i in 1200:
		if page._choice != null and page._choice.visible:
			break
		await get_tree().process_frame
	if page._choice == null or not page._choice.visible:
		print("inventory: paragon: the gate opened no window")
	else:
		await picture.call("_choice")
		await click.call(page._choice.window, "Right_Arrow")
		print("inventory: paragon: window %s, %d boards, number %d after the arrow, screen %s" % [str(page._choice.window.get_global_rect()), page._choice.boards.size(), page._choice.index + 1, str(get_viewport().get_visible_rect().size)])
		await click.call(page._choice.window, "KBM_Button_Preview")
		await picture.call("_preview")
		await click.call(page._choice.row, "Button_RotateBoard")
		print("inventory: paragon: preview %s, its row %s" % [str(page.board.preview), str(page._choice.row.get_global_rect())])
		await picture.call("_preview_turned")
		await click.call(page._choice.row, "Button_AttachBoard")
	var put: bool = paragon.attached.size() == 2 and int(paragon.attached[1].turn) == 1 and page.board.preview.is_empty()
	page.board.zoom = page.board.ZOOM_MIN
	page.board.centre_on(gate)
	await picture.call("_boards")
	print("inventory: paragon: gate %s unlocked %s, second board attached %s, %d nodes unlocked" % [str(gate), str(paragon.owned.has(gate)), str(put), paragon.owned.size()])
	paragon.paragon_level = had
	paragon.from_save(held)
	page.board.zoom = page.board.ZOOM
	page.board.centre_on(paragon.start_place())
	# in a check's own save folder: two nodes unlocked stay so, written and read back, for a second
	# run over the same folder to find (the line "at the start" above)
	const SaveGame = preload("res://viewer/save_game.gd")
	if SaveGame.current != "" and SaveGame.dir != SaveGame.DEFAULT_DIR and paragon.owned.size() == 1:
		paragon.paragon_level = had + 2
		for i in 2:
			for q in paragon.joined(paragon.owned.keys()[-1]):
				if paragon.buy(q):
					break
		paragon.paragon_level = had
		var want: String = JSON.stringify(JSON.parse_string(JSON.stringify(paragon.to_save())))
		var wrote: bool = SaveGame.save("", "the paragon check")
		var body: Dictionary = SaveGame.read(SaveGame.current)
		var got: String = JSON.stringify((body.get("parts", {}) as Dictionary).get("paragon"))
		print("inventory: paragon: two nodes kept %s, saved %s, the file holds them %s" % [str(paragon.owned.keys()), str(wrote), str(got == want)])
	page.show_paragon(false)
	print("inventory: paragon: back on the tree %s" % str(page.tree.visible))


# The page's assign button clicked with the mouse: its window opens beside the panel; a skill
# clicked in it and the key 2 put it on the bar's second slot. The bar is put back after.
func _check_assign(page, path: String) -> void:
	var press := func(at: Vector2):
		for down in [true, false]:
			var ev := InputEventMouseButton.new()
			ev.button_index = MOUSE_BUTTON_LEFT
			ev.pressed = down
			ev.position = at
			ev.global_position = at
			Input.parse_input_event(ev)
			for i in 4:
				await get_tree().process_frame
	var middle := func(c: Control) -> Vector2: return c.get_global_transform_with_canvas() * (c.size / 2.0)
	var button := page.panel.find_child("SkillAssign_Button", true, false) as Control
	if button == null:
		print("inventory: assign: no button")
		return
	await press.call(middle.call(button))
	for i in 600:
		if page._assign != null:
			break
		await get_tree().process_frame
	if page._assign == null:
		print("inventory: assign: the button at %s opened no window" % str(middle.call(button)))
		return
	for i in 20:
		await get_tree().process_frame
	var w = page._assign
	var screen_rect := get_viewport().get_visible_rect()
	var box: Rect2 = w.window.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, w.window.size)
	var beside: Rect2 = page.panel.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, page.panel.size)
	print("inventory: assign: window %s, panel %s, on the screen %s, over the panel %s" % [str(box), str(beside), screen_rect.encloses(box), box.intersects(beside)])
	var slots: Dictionary = skills.slots.duplicate()
	for b in w.window.find_children(w.CELL_BUTTON, "Button", true, false):
		if not w._on(b):
			continue
		await press.call(middle.call(b))
		var power := int(b.get_meta("power", 0))
		var picked := int(w.picked)
		get_viewport().get_texture().get_image().save_png(path)
		for down in [true, false]:
			var key := InputEventKey.new()
			key.keycode = KEY_2
			key.pressed = down
			Input.parse_input_event(key)
			for i in 4:
				await get_tree().process_frame
		print("inventory: assign: clicked %d, picked %d, after the key 2 the second slot holds %d: %s" % [power, picked, int(skills.skill_at(1)), path])
		break
	skills.slots = slots
	skills.changed.emit()
	page._assign_next()
	print("inventory: assign: the button's second press closes the window: %s" % str(not w.visible))


## For checks: the tooltip of a cell of the bag as the mouse over it shows it (false: no such cell).
func show_tip_for(p_tab: int, index: int) -> bool:
	var cells: Array = _bag_cells.get(p_tab, [])
	if index < 0 or index >= cells.size():
		return false
	show_tab(p_tab)
	_hover = cells[index]
	_show_tip(cells[index])
	return _tip.visible


## For checks: what the panel's model plays: "<clip> at <seconds>, <tracks found> of <tracks>".
func model_clip_state() -> String:
	if _model_pivot == null:
		return "no model"
	for ap in _model_pivot.find_children("*", "AnimationPlayer", true, false):
		var player := ap as AnimationPlayer
		if not player.is_playing():
			return "not playing"
		var clip := player.get_animation(player.current_animation)
		var found := 0
		var root_here: Node = player.get_node_or_null(player.root_node)
		for t in clip.get_track_count():
			if root_here != null and root_here.get_node_or_null(NodePath(clip.track_get_path(t).get_concatenated_names())) != null:
				found += 1
		return "%s at %.2f s, %d of %d tracks found" % [player.current_animation, player.current_animation_position, found, clip.get_track_count()]
	return "no clips"


## The copy's clips made its own. A copied AnimationPlayer shares the hero's clips, whose tracks
## name the skeleton by its path under the hero's model (clip_anim.gd); in the copy that path
## leads nowhere when a node on it has an engine-given name ("@Node3D@12": the copy's node is
## named anew), so the copy stood still and the engine wrote a warning for every bone, every
## frame. Each player of the copy gets a library of its own with the clip MODEL_CLIP alone, its
## tracks on the copy's skeleton, and plays it. The hero's clips are not touched.
static func own_clips(source: Node3D, copy: Node3D) -> void:
	var from := source.find_children("*", "Skeleton3D", true, false)
	var to := copy.find_children("*", "Skeleton3D", true, false)
	if from.is_empty() or to.is_empty():
		return
	var players := copy.find_children("*", "AnimationPlayer", true, false)
	var theirs := source.find_children("*", "AnimationPlayer", true, false)
	for i in players.size():
		var player := players[i] as AnimationPlayer
		var clip: Animation = player.get_animation(MODEL_CLIP).duplicate() if player.has_animation(MODEL_CLIP) else null
		for lib_name in player.get_animation_library_list():
			player.remove_animation_library(lib_name)
		if clip == null or i >= theirs.size():
			continue
		# the tracks' paths start at the player's root node: the same place in the two trees
		var root_there: Node = (theirs[i] as AnimationPlayer).get_node_or_null((theirs[i] as AnimationPlayer).root_node)
		var root_here: Node = player.get_node_or_null(player.root_node)
		if root_there == null or root_here == null or not root_there.is_ancestor_of(from[0]) or not root_here.is_ancestor_of(to[0]):
			continue
		var was := String(root_there.get_path_to(from[0]))
		var now := String(root_here.get_path_to(to[0]))
		for t in clip.get_track_count():
			var tp := clip.track_get_path(t)
			if String(tp.get_concatenated_names()) == was:
				clip.track_set_path(t, NodePath("%s:%s" % [now, tp.get_concatenated_subnames()]))
		var lib := AnimationLibrary.new()
		lib.add_animation(MODEL_CLIP, clip)
		player.add_animation_library("", lib)
		player.play(MODEL_CLIP)


# Whether the game's worker is at the storage now (the autoload Game, when there is one).
func _storage_busy() -> bool:
	var g := get_node_or_null("/root/Game") if is_inside_tree() else null
	return g != null and bool(g.get("busy"))


func _doll_camera() -> Dictionary:
	if _doll_view != null:
		return _doll_view
	# The storage is not safe for two threads: while the game's worker reads it (game.gd
	# `busy`), nothing is read here; ours for now, and asked again a frame later.
	if _storage_busy():
		if is_inside_tree() and not _frame_again:
			_frame_again = true
			get_tree().process_frame.connect(_frame_model_again, CONNECT_ONE_SHOT)
		return {}
	_doll_view = {}
	var cls = JSON.parse_string(storage.record_json(int(inventory.class_sno)))
	if not (cls is Dictionary):
		return _doll_view
	var named := {}                          # the cameras the class names for other screens
	for k in cls:
		if String(k).ends_with("CameraName") and (cls[k] is float or cls[k] is int):
			named[int(cls[k])] = true
	var world = JSON.parse_string(storage.record_json(_sno_of(cls.get("snoInventoryUIWorld"))))
	var scene_sno := 0
	if world is Dictionary:
		for sd in world.get("ptServerData", []):
			for ch in (sd.get("ptSceneChunks", []) if sd is Dictionary else []):
				if scene_sno == 0 and ch is Dictionary:
					scene_sno = _sno_of(ch.get("snoname"))
	var scene = JSON.parse_string(storage.record_json(scene_sno)) if scene_sno > 0 else null
	if not (scene is Dictionary):
		return _doll_view
	var spot = null
	var cam = null
	for layer in scene.get("arLayers", []):
		var ms = JSON.parse_string(storage.record_json(_sno_of(layer.get("snoLayerMarkerset")))) if layer is Dictionary else null
		if not (ms is Dictionary):
			continue
		for m in ms.get("tMarkerSet", []):
			if not (m is Dictionary):
				continue
			var base: Array = m.get("ptBase", []) if m.get("ptBase") is Array else []
			var kind := String(base[0].get("__type", "")) if not base.is_empty() and base[0] is Dictionary else ""
			var who = m.get("snoname")
			if spot == null and who is Dictionary and String(who.get("name", "")) == MODEL_SPOT_ACTOR:
				spot = m
			elif cam == null and kind == "MarkerCameraData" and not named.has(int(m.get("dwHash", 0))):
				cam = m
	if spot == null or cam == null:
		return _doll_view
	var q: Dictionary = cam.transform.get("q", {})
	var turn := Quaternion(float(q.get("x", 0)), float(q.get("y", 0)), float(q.get("z", 0)), float(q.get("w", 1))).normalized()
	var from := _scene_point(cam.transform.get("wp", [])) - _scene_point(spot.transform.get("wp", []))
	var place := _scene_point(cam.transform.get("wp", []))
	var env = world.get("tEnvironment")
	var weather := _sno_of(env.get("snoWeather")) if env is Dictionary else 0
	_doll_view = {"at": _to_view(from), "look": _to_view(turn * Vector3.RIGHT), "fov": rad_to_deg(float(cam.ptBase[0].get("aFOV", 0.0))),
		"scene": scene_sno, "spot": _scene_point(spot.transform.get("wp", [])),
		"camera": [place.x, place.y, place.z, turn.x, turn.y, turn.z, turn.w],
		"weather": WeatherScript.read(storage, weather) if weather > 0 else {}}
	return _doll_view


func _sno_of(v) -> int:
	return int(v.get("sno", 0)) if v is Dictionary else 0


func _scene_point(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2])) if a is Array and a.size() >= 3 else Vector3.ZERO


# The game's space (Z up) to the view's (Y up).
func _to_view(v: Vector3) -> Vector3:
	return Vector3(v.x, v.z, -v.y)


# The camera: the game's own for the doll (_doll_camera), the model standing on the hero's spot;
# with none in the records, ours: before the model (it faces +X), far enough for the whole of
# it to fit the view.
func _frame_model() -> void:
	if _model_view == null or _model_pivot == null or not _model_view.visible:
		return
	var doll := _doll_camera()
	if not doll.is_empty() and float(doll.fov) > 0.0:
		_model_camera.fov = float(doll.fov)
		_model_camera.look_at_from_position(doll.at, (doll.at as Vector3) + (doll.look as Vector3), Vector3.UP)
		_model_camera.near = 0.1
		_model_camera.far = (doll.at as Vector3).length() * 4.0 + 10.0
		_size_model.call_deferred()          # the whole backdrop, now that the camera is known
		_doll_room.call_deferred()
		return
	_model_camera.fov = MODEL_FOV
	var box := AABB()
	var first := true
	for m in _model_pivot.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.mesh == null or not mi.visible:
			continue
		# its place under the pivot from the nodes' own transforms (no tree is needed for it)
		var to_pivot := Transform3D.IDENTITY
		var at: Node = mi
		while at != null and at != _model_pivot:
			if at is Node3D:
				to_pivot = (at as Node3D).transform * to_pivot
			at = at.get_parent()
		var b: AABB = to_pivot * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if first:
		return
	var view := _model_view.size
	var aspect := view.x / view.y if view.y > 0.0 else 1.0
	var half := tan(deg_to_rad(MODEL_FOV) * 0.5)
	# the model may be turned, so its widest way across counts as its width
	var across := maxf(box.size.x, box.size.z)
	var away := maxf(box.size.y * 0.5 / half, across * 0.5 / (half * aspect)) * MODEL_ROOM + across * 0.5
	var mid := box.get_center()
	_model_camera.look_at_from_position(mid + Vector3(away, 0.0, 0.0), mid, Vector3.UP)
	_model_camera.near = maxf(0.05, away * 0.05)
	_model_camera.far = away * 4.0 + 10.0


func _model_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and ((e as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT) != 0 and _model_pivot != null:
		_model_turn += (e as InputEventMouseMotion).relative.x * MODEL_DRAG
		_turn_model()


func _drop_model() -> void:
	if _model_pivot != null:
		for old in _model_pivot.get_children():
			_model_pivot.remove_child(old)
			old.queue_free()
	if _model_view != null:
		_model_view.visible = false
	_room_on(false)


# ---- opening ----

func is_open() -> bool:
	return visible


func open() -> void:
	if panel == null or visible:
		return
	visible = true
	_read_ahead()
	_show_model()
	refresh()
	opened.emit()


func close() -> void:
	if not visible:
		return
	visible = false
	_hover = null
	if numbers_window != null:
		numbers_window.visible = false
	if _tip != null:
		_hide_tip()
	_drop_model()                            # the copy is not kept while the screen is shut
	closed.emit()


# What this window leaves free of the screen at its left, in pixels, for who draws there as well
# (talk_ui.gd asks the group SIDE_WINDOWS); the whole width while it is shut or a page over the whole
# screen is shown.
const SIDE_WINDOWS := "side_windows"
func free_left() -> float:
	return panel.get_global_rect().position.x if visible and panel != null and main_screen == MAIN_SCREEN else size.x


# Whether it lies over the whole screen: a page other than the character's own panel (hud_globes.gd asks).
func covers_all() -> bool:
	return visible and main_screen != MAIN_SCREEN


func toggle() -> void:
	if visible:
		close()
	else:
		open()


# A tip taller than the screen is moved by the wheel.
func _input(e: InputEvent) -> void:
	if visible and _tip != null and storage != null and UiDialog.tip_wheel(e, [_tip, _tip_worn], get_global_rect(), size.y / UiDialog.DESIGN.y, storage):
		get_viewport().set_input_as_handled()


func _unhandled_input(e: InputEvent) -> void:
	if not listen or panel == null:
		return
	if e is InputEventKey and e.pressed and not e.echo:
		# a main page's key (ui_main_tabs.gd): opens the screen at that page, or shuts it when
		# that page is the one shown
		var screen := main_tabs.screen_of_key(e as InputEventKey) if main_tabs != null else ""
		if screen != "":
			if visible and main_screen == screen:
				close()
			else:
				open()
				show_main(screen)
			get_viewport().set_input_as_handled()
		elif Controls.pressed(e, "equippables"):
			toggle()
			if visible:
				show_main(MAIN_SCREEN)
			get_viewport().set_input_as_handled()
		elif visible and (e as InputEventKey).keycode == CLOSE_KEY:
			close()
			get_viewport().set_input_as_handled()
	elif not (e is InputEventMouse) and Controls.pressed(e, "equippables"):
		toggle()
		get_viewport().set_input_as_handled()
