# The strip over the hero's panels: the title of the page shown with its key, and the buttons
# of the main pages (character, the class's own page, abilities, activities).
#
#   const UiMainTabs = preload("res://viewer/ui_main_tabs.gd")
#   var tabs := UiMainTabs.new()
#   tabs.setup(storage, ui, class_sno)     # reads records: not beside the game's worker
#   tabs.chosen.connect(func(screen): ...)  # "Inventory", "NecromancerMechanic", "Abilities", ...
#   tabs.select("Inventory")
#   tabs.place(area)                       # area: the design size of the screen (ui_dialog.gd)
#
# What is the game's: the dialog MainInGameMenu (142317), its template Template_MenuPanel as the
# instance MenuPanel_PlayerRight has it (at the right, the tiled plate MenuNav_Panel_Half):
#   MenuPanelBackground (Template_MenuPanelBackground): the plate, MenuTitle_Text (the page's
#     name, string list MenuNav) and MenuTitle_Prompt (the page's key);
#   MainMenuStack: a radio button per page (Template_MainMenu_IconOnly: 65 x 50, the picture
#     40 x 40, plates BtnMainNavOptm_UnSelected / _UnSelectedOver / _Selected). Each button names
#     its screen (szIDGeneric02 "screen_Inventory", "screen_NecromancerMechanic", ...), its
#     title (the override of MenuText) and its key (the override of HotkeyPrompt:
#     "{hotkey:Equippables}", "{hotkey:Class_Screen}", "{hotkey:Abilities}", "{hotkey:WarFronts}").
# What is ours (the game decides these in its code):
#   which buttons are shown: the record's own state (bActive), but a class page (its key is
#     Class_Screen) only for the hero's class, and not the pages of rule panel.tabs_not_offered;
#   whose a class page is: the page MainMenu_<X> of the class whose record name begins with <X>
#     (Necro: Necromancer, Druid, Rogue, Spiritborn, Paladin, Warlock); MainMenu_Expertise has
#     no class in its name: it is the page of the class whose record has weapon expertise data
#     (tBarbData.arWeaponExpertiseData);
#   the keys: the bindings are the player's settings, not records; rules panel.key_<hotkey name>;
#   the strip's size: the record's least size (nMinWidth 850, nMinHeight 68), at the right edge.
extends Control

signal chosen(screen: String)

const PanelKit = preload("res://viewer/ui_panel_kit.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const Rules = preload("res://viewer/rules.gd")
const Controls = preload("res://viewer/controls.gd")

const DIALOG := 142317                       # MainInGameMenu
const TEMPLATE := "Template_MenuPanel"
const PANEL := "MenuPanel_PlayerRight"
const STACK := "MainMenuStack"
const CONTAINER := "MainMenuContainer"
const BACKGROUND := "MenuPanelBackground"
const TITLE := "MenuTitle_Text"
const PROMPT := "MenuTitle_Prompt"
const TAB_TITLE := "MenuText"                # the tab's own text control: its override is the page's name
const TAB_KEY := "HotkeyPrompt"              # the tab's key prompt: its override names the hotkey
const SCREEN_PREFIX := "screen_"
const TAB_PREFIX := "MainMenu_"
const CLASS_HOTKEY := "Class_Screen"         # the hotkey every class page has
const EXPERTISE_TAB := "MainMenu_Expertise"
const GROUP_PLAYER_CLASS := 74
# a tab's marks of run-time states (news, sales, points to spend): ours, none is shown
const TAB_MARKS := ["Notification_Pip", "Nav_Indicators", "Nav_Indicator_Icons", "Indicator_Banner", "Indicator_Icon", "NotificationBlinker", "NewSkill_Icon"]

# Ours: the main pages the record has on that the play has nothing for (the mercenaries').
static var NOT_OFFERED: Array = Array(Rules.text("panel.tabs_not_offered", "MainMenu_Mercenary").split(",", false))
# Ours: the strip's least size when the record gives none.
static var WIDTH: float = Rules.num("panel.strip_width", 850.0)
static var HEIGHT: float = Rules.num("panel.strip_height", 68.0)

var storage
var kit: PanelKit
var panel: Control
## The pages shown, in the record's order: {name, screen, title, hotkey, key (text), button}.
var tabs: Array = []
var current := ""


## The key of a hotkey of the game as the rules have it ("" none): rule panel.key_<name>, e.g.
## panel.key_warfronts "Shift+A"; those of controls.gd are the player's binding.
static func key_text(hotkey: String) -> String:
	if hotkey == "":
		return ""
	if Controls.ACTIONS.has(hotkey.to_lower()):
		return Controls.key_of(hotkey.to_lower())
	var defaults := {"warfronts": "Shift+A", "mercenaries": ""}
	return Rules.text("panel.key_" + hotkey.to_lower(), String(defaults.get(hotkey.to_lower(), "")))


## Whether a key press is the key written as `text` ("C", "Shift+A").
static func key_matches(e: InputEventKey, text: String) -> bool:
	if text == "":
		return false
	var parts := text.split("+", false)
	var code := OS.find_keycode_from_string(String(parts[parts.size() - 1]).strip_edges())
	var shift := false
	for i in parts.size() - 1:
		if String(parts[i]).strip_edges().to_lower() == "shift":
			shift = true
	return code != KEY_NONE and e.keycode == code and e.shift_pressed == shift


func setup(p_storage, p_ui, class_sno: int) -> bool:
	storage = p_storage
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t0 := Time.get_ticks_msec()
	kit = PanelKit.new(storage, p_ui, DIALOG, _clicked)
	if not kit.ok():
		return false
	var t1 := Time.get_ticks_msec()
	panel = kit.panel(TEMPLATE, PANEL)
	if panel == null:
		return false
	add_child(panel)
	var t2 := Time.get_ticks_msec()
	# The strip is as wide as its least size and its parts fill it: the record says so with
	# bEncloseChildren and nMinWidth / nMinHeight, which ui_dialog.gd does not lay out, so the
	# two holders are stretched here (ours, the same picture).
	for n in [CONTAINER, BACKGROUND]:
		var c := kit.node(n)
		if c != null and c.has_meta("ui_style"):
			var num: Dictionary = (c.get_meta("ui_style") as Dictionary).num
			num["eHorizontalAnchoring"] = 3
			num["eVerticalAnchoring"] = 3
			for f in ["nLeft", "nRight", "nTop", "nBottom", "nWidth", "nHeight"]:
				num.erase(f)
	_read_tabs(class_sno)
	# for the log: where the strip's build goes
	print("main tabs: the kit %d ms, the strip's template %d ms, the tabs (class facts, plates, icons) %d ms" % [t1 - t0, t2 - t1, Time.get_ticks_msec() - t2])
	return true


# The record's name of a class ("Necromancer") and whether it has weapon expertise data.
func _class_facts(class_sno: int) -> Dictionary:
	var out := {"name": "", "expertise": false}
	for en in storage.toc_entries(GROUP_PLAYER_CLASS):
		if int(en.id) == class_sno:
			out.name = String(en.name)
	var j = JSON.parse_string(storage.record_json(class_sno))
	if j is Dictionary and j.get("tBarbData") is Dictionary:
		var list = j.tBarbData.get("arWeaponExpertiseData")
		out.expertise = list is Array and not (list as Array).is_empty()
	return out


func _read_tabs(class_sno: int) -> void:
	var facts := _class_facts(class_sno)
	var record: Dictionary = kit.template(DIALOG, UiDialog.name_hash(TEMPLATE))
	var stack := kit.node(STACK)
	if stack == null:
		return
	for b in stack.get_children():
		if not (b is Button) or not String(b.name).begins_with(TAB_PREFIX):
			if b is Control and not (b is Button):
				(b as Control).visible = false   # the pad's arrows at the strip's ends
			continue
		var tab := {"name": String(b.name), "screen": "", "title": "", "hotkey": "", "key": "", "button": b}
		var fields := kit.raw_fields(TEMPLATE, tab.name)
		tab.screen = String(fields.get("szIDGeneric02", "")).trim_prefix(SCREEN_PREFIX)
		for o in PanelKit._record_control(record, tab.name).get("overrides", []):
			if String(o.path) == TAB_TITLE:
				tab.title = String(o.style.get("text", ""))
			elif String(o.path) == TAB_KEY:
				tab.hotkey = String(o.style.get("text", "")).trim_prefix("{hotkey:").trim_suffix("}")
		tab.key = key_text(tab.hotkey)
		var on: bool = (b as Control).visible and not (tab.name in NOT_OFFERED)
		if tab.hotkey == CLASS_HOTKEY or tab.name == EXPERTISE_TAB:
			var of_class := String(tab.name).trim_prefix(TAB_PREFIX)
			on = facts.expertise if tab.name == EXPERTISE_TAB else (facts.name != "" and String(facts.name).to_lower().begins_with(of_class.to_lower()))
		(b as Control).visible = on and tab.screen != ""
		if not (b as Control).visible:
			continue
		kit.add_plates(b as Button, fields)
		kit.add_icon(b as Button, fields)
		for mark in TAB_MARKS:
			for c in (b as Node).find_children(mark, "Control", true, false):
				(c as Control).visible = false
		(b as Button).text = ""
		(b as Button).tooltip_text = tab.title
		tabs.append(tab)


func _clicked(_control_name: String, control) -> void:
	for tab in tabs:
		if tab.button == control:
			select(String(tab.screen))
			chosen.emit(String(tab.screen))
			return


## The tab of a screen ({} when it is not shown).
func tab_of(screen: String) -> Dictionary:
	for tab in tabs:
		if String(tab.screen) == screen:
			return tab
	return {}


## The screen whose key was pressed ("" none).
func screen_of_key(e: InputEventKey) -> String:
	for tab in tabs:
		if Controls.pressed(e, String(tab.hotkey).to_lower()) if Controls.ACTIONS.has(String(tab.hotkey).to_lower()) else key_matches(e, String(tab.key)):
			return String(tab.screen)
	return ""


## Marks a page as the one shown: its button chosen, its name and key in the title.
func select(screen: String) -> void:
	var tab := tab_of(screen)
	if tab.is_empty():
		return
	current = screen
	for t in tabs:
		kit.chosen(t.button as Button, String(t.screen) == screen)
	var title := kit.node(TITLE) as Label
	if title != null and int(((title.get_meta("ui_style", {}) as Dictionary).get("num", {}) as Dictionary).get("bTextAllCaps", 0)) != 0:
		title.uppercase = true
		title.clip_text = false              # a capital's accent ("POSTAĆ") stands above the line
	if title != null:
		title.text = String(tab.title)
	var prompt := kit.node(PROMPT) as Label
	if prompt != null:
		prompt.text = String(tab.key).replace("+", " + ")
		prompt.visible = String(tab.key) != ""
	if panel != null and panel.size.x > 0.0:
		kit.place(panel, Rect2(panel.position, panel.size))
		_centre_icons()


## Puts the strip at the top right of a screen of `area` design pixels; returns its rectangle.
func place(area: Vector2) -> Rect2:
	if panel == null:
		return Rect2()
	var num: Dictionary = (panel.get_meta("ui_style") as Dictionary).get("num", {})
	var w := maxf(float(num.get("nMinWidth", WIDTH)), 1.0)
	var h := maxf(float(num.get("nMinHeight", HEIGHT)), 1.0)
	var rect := Rect2(area.x - w, 0.0, w, h)
	kit.place(panel, rect)
	_centre_icons()
	return rect


# A tab's picture in the middle of its button (the button gets its size when the strip is laid out).
func _centre_icons() -> void:
	for tab in tabs:
		var b := tab.button as Button
		var icon := b.get_node_or_null(PanelKit.ICON_NAME) as Control
		if icon != null:
			icon.set_anchors_preset(Control.PRESET_TOP_LEFT)
			icon.position = (b.size - icon.size) / 2.0
