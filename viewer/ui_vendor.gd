# The screen of a person of service: a shop's goods, buy-back and the hero's money; a craftsman's
# services and recipes. What the persons offer comes from viewer/vendors.gd, the items from
# viewer/items.gd, the bag and the money from viewer/inventory.gd.
#
#   const UiVendor = preload("res://viewer/ui_vendor.gd")
#   var shop := UiVendor.new()
#   add_child(shop)
#   shop.setup(storage, ui, items, inventory, vendors, {"level": 1, "class_sno": ..., "female": false})
#   shop.open(actor_sno)        # a healer has no screen: it heals at once (signal healed)
#   shop.close()                # also Escape; the caller closes it when the hero walks away
#
# Signals: opened(actor), closed(actor), bought(instance), sold(instance), crafted(result),
# healed(result), said(conversation, who) (a talk of the person to play: greeting, goodbye, ...).
#
# Selling: a thing dragged from the inventory screen (ui_inventory.gd: its drag carries
# {"inventory_cell": cell with tab and index}) onto the shop's panel is sold, as in the game (the
# record's SellArea is a button the size of the panel). sell_cell(tab, index) does the same.
#
# What is the game's and what is ours:
#   The game's shop is the dialog Shop (group 46, 4038): the root instances Template_ShopContainer
#   at the left (the shop) and the right (the hero's inventory, a template of InventoryGrid); the
#   shop itself is Template_Shop: Shop_Items > Shop_scroll (Shop_BackgroundArt, Shop_list: a list
#   of Shop_ListItem rows = shop_item_Icon 60 x 90, shop_item_Name, shop_item_Text the price),
#   VendorLeft (the vendor's 3D portrait and VendorDetails), Shop_Buyback (Shop_BuybackText,
#   buybackBag: cells of Shop_Item_Window), CurrenciesContainer, SellArea.
#   From that record come: the sizes and places of those parts (read from the built template's
#   styles, see _n), their pictures, the texts (the string list Shop 4274) and the font.
#   OURS: putting the parts on the screen (most of the template's frames are styles and templates
#   of other dialogs: StyleWindows 207620, StyleButtons, MainInGameMenu, InventoryGrid; ui_dialog.gd
#   does not follow those, so the tree it builds has no frame and some parts no size), the rows'
#   filling, the dark ground, the mouse (right click or double click buys), the tooltip's box.
#   NOT DRAWN: the vendor's portrait (VendorDefinition.snoPortraitWorld, a world with a camera),
#   the banner's tabs, the button legend.
#   The restock timer (VendorDefinition.fShowRestockTimer): the texts Shop.InventoryReset_Label
#   and InventoryReset_Countdown {s1}; ours: its place (the note's line), the time written m:ss,
#   and the period (vendors.restock_left).
#   A craftsman's repair (the tab of eTabType 3): ours as a whole (vendors.gd "Durability and
#   repair"): a row for all and a row per worn thing, the price by Shop.Repair_Cost.
#   The craftsman's screen is OURS as a whole, made of the shop's parts: the game's is
#   Crafting_All (334274) with one panel template per tab in further dialogs
#   (CrafterTabDefinition.hPanelTemplate: Crafting_CraftItems 1532161, Crafting_SalvageItems
#   1527370, ...), joined by the game's code through the names in CrafterDefinition
#   (szTabContainerName, szPanelContainerName).
extends Control

signal opened(actor: int)
signal closed(actor: int)
signal bought(instance: Dictionary)
signal sold(instance: Dictionary)
signal crafted(result: Dictionary)
signal healed(result: Dictionary)
signal said(conversation: int, who: int)
signal bag_tab_wanted(tab: int)                  # a tab that takes things of one of the bag's tabs is shown
signal did(what: String, instance: Dictionary)   # "stash_take", "stash_put", "socket", "unsocket", "salvage", "repair", "repair_all": for item_sound.gd

const UiDialog = preload("res://viewer/ui_dialog.gd")
const CodexSections = preload("res://viewer/codex_sections.gd")
const GameText = preload("res://viewer/game_text.gd")
const UiStash = preload("res://viewer/ui_stash.gd")    # the chest's own window
const UiSound = preload("res://viewer/ui_sound.gd")    # the scroll bars' sounds

const DIALOG := 4038                          # Shop
const SHOP_TEMPLATE := "Template_Shop"
const FONT := 1300                            # SansSerif, as the inventory panel
const TOOLTIP_STYLE := 478952                 # the tiled style DefaultTooltip (ui_inventory.gd)
const HIGHLIGHT_STYLE := 585031               # the cell's highlight (ui_inventory.gd)
const CLOSE_KEY := KEY_ESCAPE
# Ours: the tooltip's box (the same numbers as ui_inventory.gd).
const TIP_WIDTH := 440.0
const TIP_NAME_SIZE := 26
const TIP_TEXT_SIZE := 20
const TIP_MARGIN := 18
# Ours: text sizes and colours of the rows.
const NAME_SIZE := 22
const PRICE_SIZE := 20
const TITLE_SIZE := 34
const TEXT_COLOR := Color(0.86, 0.82, 0.74)
const DIM_COLOR := Color(0.6, 0.56, 0.5)
const GOLD_COLOR := Color(0.95, 0.82, 0.45)
const LACK_COLOR := Color(0.9, 0.3, 0.25)
const ROW_GAP := 4.0
# The colour of a name by quality: ui_inventory.gd's table (the game's named colours, else ours).
const QUALITY_COLORS := [
	[["c_white", "c_common"], Color(0.85, 0.83, 0.78)],
	[["c_magic", "c_blue"], Color(0.42, 0.55, 0.95)],
	[["c_rare", "c_yellow"], Color(0.95, 0.85, 0.35)],
	[["c_legendary", "c_orange"], Color(0.95, 0.55, 0.2)],
	[["c_unique", "c_gold"], Color(0.8, 0.66, 0.42)],
	[["c_mythic", "c_purple"], Color(0.72, 0.45, 0.9)],
	[["c_set", "c_green"], Color(0.3, 0.85, 0.35)],
]
const LINE_COLORS := {"type": Color(0.7, 0.66, 0.6), "flavor": Color(0.62, 0.52, 0.4), "requirement": Color(0.7, 0.66, 0.6), "value": Color(0.7, 0.66, 0.6)}

var storage
var ui                                        # SwUi with its frames built
var items                                     # viewer/items.gd
var inventory                                 # viewer/inventory.gd
var vendors                                   # viewer/vendors.gd
var hero := {}                                # level, class_sno, female
var actor := -1                               # the person the screen is open for
var restock := 0                              # the seed of the shop's goods (stock())
var _opened_seed := -1                        # the seed open() was given (-1: the goods follow the restock clock)
const SHOP_TEXTS := 4274                      # the string list Shop
var listen := true                            # closes on its own key

var dlg: UiDialog
var _sources: Array = []                      # the built templates: read for their styles, not shown
var _root: Control                            # design pixels (1920 x 1200 high), scaled
var _panel: Control
var _backing: ColorRect
var _art: TextureRect
var _title: Label
var _subtitle: Label
var _gold: Label
var _note: Label
var _scroll: ScrollContainer
var _bar_w := 0.0                             # the width of the list's scroll bar (_dress_scroll)
var _rows: VBoxContainer
var _side: VBoxContainer                      # a craftsman's services
var _buyback_box: Control
var _buyback_title: Label
var _buyback_row: HBoxContainer
var _detail: VBoxContainer                    # a recipe's ingredients
var _tip: PanelContainer
var _tip_box: VBoxContainer
var _icons := {}
var _service := {}                            # the chosen service of a craftsman
var _recipe := {}                             # the chosen recipe
var _crafts := 0                              # counts the things made: the next one's seed
var _stash: Control                           # ui_stash.gd: shown in the panel's place for the chest


# A row of the list or a cell of the buy-back: a thing with a picture, a name and a price.
class Row extends Control:
	var screen
	var payload := {}                         # {instance} | {recipe} | {buyback: index}
	var back: Panel
	var icon: TextureRect
	var name_label: Label
	var price_label: Label
	var needs_label: Label                    # the materials asked, left of the gold on the price's line

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		back = Panel.new()
		icon = TextureRect.new()
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		name_label = Label.new()
		# one line, cut with an ellipsis: a wrapping label grows by itself and leaves its row
		name_label.clip_text = true
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		price_label = Label.new()
		price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		price_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		needs_label = Label.new()
		needs_label.clip_text = true
		needs_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		needs_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		for c in [back, icon, name_label, needs_label, price_label]:
			(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(c)
		back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _notification(what: int) -> void:
		if screen == null:
			return
		if what == NOTIFICATION_MOUSE_ENTER:
			screen._hovered(self)
		elif what == NOTIFICATION_MOUSE_EXIT:
			screen._unhovered(self)

	func _gui_input(e: InputEvent) -> void:
		var mb := e as InputEventMouseButton
		if screen == null or mb == null or not mb.pressed:
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT or (mb.button_index == MOUSE_BUTTON_LEFT and mb.double_click):
			screen._act(self)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			screen._chosen(self)
			accept_event()


# The shop's panel takes a thing dragged from the inventory screen: it is sold.
class SellArea extends Control:
	var screen

	func _can_drop_data(_at: Vector2, data: Variant) -> bool:
		return screen != null and screen.can_sell_drop(data)

	func _drop_data(_at: Vector2, data: Variant) -> void:
		if screen != null:
			screen.sell_drop(data)


func setup(p_storage, p_ui, p_items, p_inventory, p_vendors, p_hero := {}) -> bool:
	storage = p_storage
	ui = p_ui
	items = p_items
	inventory = p_inventory
	vendors = p_vendors
	hero = p_hero
	mouse_filter = Control.MOUSE_FILTER_IGNORE          # only the panel takes the mouse
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	var t0 := Time.get_ticks_msec()
	dlg = UiDialog.new(storage, ui)
	dlg.templates_by_hash = true
	var built: Control = dlg.build(DIALOG)
	var t1 := Time.get_ticks_msec()
	if dlg.dialog.is_empty():
		built.free()
		return false
	built.free()                                        # the root only instances the containers
	dlg.nodes.clear()
	# kept out of the tree: the templates' styles are read (sizes, pictures, texts)
	for t in [SHOP_TEMPLATE, "Shop_ListItem", "Shop_Item_Window"]:
		var made: Control = dlg.instance_template(t)
		if made != null:
			_sources.append(made)
	var t2 := Time.get_ticks_msec()
	_make()
	var t3 := Time.get_ticks_msec()
	_stash = UiStash.new()
	add_child(_stash)
	move_child(_stash, _tip.get_index())                 # under the tooltip
	_stash.setup(storage, items, inventory, vendors, hero, dlg, self)
	_stash.did.connect(func(what, inst): did.emit(what, inst))
	_stash.close_asked.connect(close)
	if inventory != null and inventory.has_signal("changed"):
		inventory.changed.connect(_refresh_money)
	resized.connect(_layout)
	var t4 := Time.get_ticks_msec()
	_layout()
	var t5 := Time.get_ticks_msec()
	print("shop: set up in %d ms (the dialog's record and root %d, its three templates %d, the screen's parts %d, the chest's part %d, the layout %d)" % [t5 - t0, t1 - t0, t2 - t1, t3 - t2, t4 - t3, t5 - t4])
	return true


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for c in _sources:
			if is_instance_valid(c) and not (c as Node).is_inside_tree():
				(c as Node).free()
		_sources.clear()


# ---- the record's values ----

# A control of the built template by its name in the record (null when ui_dialog.gd did not make it).
func _src(n: String) -> Control:
	var c = dlg.nodes.get(n) if dlg != null else null
	return c if c is Control and is_instance_valid(c) else null


# A number of a control's style (nWidth, nHeight, nTop, ...), else `def` (the record's own value,
# written at the call so the screen stands when the control was not built).
func _n(control: String, key: String, def: float) -> float:
	var c := _src(control)
	if c == null or not c.has_meta("ui_style"):
		return def
	return float(((c.get_meta("ui_style") as Dictionary).get("num", {}) as Dictionary).get(key, def))


# A picture of a control's style (hImageFrame, ...), or null.
func _picture(control: String, key := "hImageFrame") -> Texture2D:
	var c := _src(control)
	if c == null or not c.has_meta("ui_style"):
		return null
	var h := int(((c.get_meta("ui_style") as Dictionary).get("images", {}) as Dictionary).get(key, 0))
	return dlg.image(h) if h != 0 else null


# The text the record gives a Text control (its hText, a label of the string list Shop 4274).
func _text_of(control: String) -> String:
	var c := _src(control)
	return GameText.plain((c as Label).text) if c is Label else ""


# ---- building ----

func _make() -> void:
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	# the panel: SellArea of the record (nTop 80, nHeight 870, nWidth 780) names the shop's width;
	# ours: the panel is the full height of the screen, at the left, as ShopContainer_Left
	var sell := SellArea.new()
	sell.screen = self
	sell.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel = sell
	_root.add_child(_panel)
	_backing = ColorRect.new()                           # ours: shown only when the ground's plate cannot be drawn
	_backing.color = Color(0.05, 0.045, 0.04, 0.94)
	_backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_backing)
	_art = TextureRect.new()                             # Shop_BackgroundArt.hImageFrame
	_art.texture = _picture("Shop_BackgroundArt")
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_SCALE
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_art)
	_title = _label(TITLE_SIZE, TEXT_COLOR)
	_subtitle = _label(PRICE_SIZE, DIM_COLOR)
	_gold = _label(NAME_SIZE, GOLD_COLOR)
	_note = _label(PRICE_SIZE, DIM_COLOR)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for l in [_title, _subtitle, _gold, _note]:
		_panel.add_child(l)
	_side = VBoxContainer.new()
	_side.add_theme_constant_override("separation", 6)
	_panel.add_child(_side)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel.add_child(_scroll)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", int(ROW_GAP))
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_rows)
	# OURS (rule "vendors.list_scroll_by_row"): as in the codex, the wheel moves a shop's and a
	# craftsman's list by a whole row (the records name no step)
	_scroll.gui_input.connect(func(ev: InputEvent):
		if Rules.flag("vendors.list_scroll_by_row", true):
			_row_wheel(ev, _scroll, _rows)
		var turned := ev as InputEventMouseButton
		if turned != null and turned.pressed and turned.button_index in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP]:
			_retip_later())
	_scroll.get_v_scroll_bar().scrolling.connect(_retip_later)    # the handle dragged
	_buyback_box = Control.new()
	_buyback_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_buyback_box)
	var frame := TextureRect.new()                       # Shop_Buyback.hImageFrame; a craftsman's: MaterialsSection_Template's
	_box_art = frame
	frame.texture = _picture("Shop_Buyback")
	frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	frame.stretch_mode = TextureRect.STRETCH_SCALE
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_buyback_box.add_child(frame)
	_buyback_title = _label(PRICE_SIZE, TEXT_COLOR)
	_buyback_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_buyback_title.text = _text_of("Shop_BuybackText")
	_buyback_box.add_child(_buyback_title)
	_buyback_row = HBoxContainer.new()
	_buyback_row.add_theme_constant_override("separation", 4)
	_buyback_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_buyback_box.add_child(_buyback_row)
	_detail = VBoxContainer.new()
	_detail.add_theme_constant_override("separation", 4)
	_buyback_box.add_child(_detail)
	_make_tip()


func _label(font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var f := dlg.font(FONT)
	if f != null:
		l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


# ---- the window's shell: the ground, the plates, the frame ----
#
# A vendor's window is the record Shop (4038), a craftsman's Crafting_All (334274); both are a
# panel of StyleWindows' PanelStyle_Container (780 wide) with a ground of PanelStyle_Content
# (the plate HellGothicChill), the frame PanelTemplate_Framing (the plate PanelFrame, its two
# filigrees and the closing button) over it and the currencies' bar (the plate
# CurrencyBackground) at the bottom. Read as the chest's window reads its own (ui_stash.gd: the
# controls' fields with their parent styles and templates; a stretched control keeps its nTop /
# nBottom / nLeft / nRight as margins).
#   Shop: Shop_Items (the ground), VendorLeft (280 wide, the plate HellGothicBase; in it the
#   vendor's 3D scene, 324 high, NOT DRAWN, and StyleWindows' LeftDetails_Template at nTop 318:
#   LeftDetails_MainContainer's picture with the name, the divider and the second line,
#   LeftDetails_TopDeco, LeftDetails_ExtraContent's plate PanelNPC_LeftDeco with the restock
#   note at ExtraContentStack.nTop, LeftDetails_BottomDeco), Shop_scroll (the list, right-anchored),
#   Shop_Buyback (bottom-anchored), BuybackDivider, CurrenciesContainer, Framing.
#   Crafting_All: Crafting_wrapper (the ground, 730 wide in the middle), in it the stack
#   Crafter_Nav_tabs from nTop 12: Crafter_Left_Content (66 high: only its header is active, the
#   craftsman's name on the plate Modal_Header as the chest's title, and CraftingLeft_HeaderDivider),
#   Nav_Tabs_BG (70 high: the tabs CrafterTab_Template 60 x 46 in a row 5 apart, the picture
#   Nav_TabDivider), Nav_Header (StyleWindows' BannerTemplate_ListTitle_Full, 55 high: the chosen
#   tab's name), then the tab's own panel down to CrafterContentContainer.nBottom; the materials'
#   box MaterialsSection_Template (180 high, bottom-anchored), Crafting_CurrenciesContainer,
#   Crafting_framing.
# Ours (the records hold no value): the tab's panel itself (the game's is a template per tab in
# further dialogs, see the head of this file): one list over the panel's width and the box of
# what the chosen row needs; that the box ends where the currencies' bar begins; the lines'
# places inside LeftDetails_MainContainer (a stack centred in it: 30, 18, 30 high, the texts'
# nMinHeight and the divider's nHeight); the money written without its picture.
# Not known: the children's field unk_bffade6 of the stack Crafter_Nav_tabs
# (-55, -70, -21); the stack is laid without it.
const CRAFT := UiStash.CRAFT
const CRAFT_ITEMS := 1532161                  # the UI record Crafting_CraftItems
const WINDOWS := UiStash.WINDOWS
var _shell: Control = null
var _ground: Control = null                   # the ground's box: a tab's panel goes into it
var _frame: Control = null
var _shell_of := ""                           # "vendor" | "crafter": whose shell stands
var _at := {}                                 # the parts' places in the panel's pixels
var _tabs: HBoxContainer = null               # a craftsman's tabs
var _head_text: Label = null                  # a craftsman's name on the header
var _banner_text: Label = null                # the chosen tab's name
var _box_art: TextureRect = null              # the picture of the box at the bottom

func _make_shell(cat: String) -> void:
	if _shell_of == cat or _stash == null:
		return
	var started := Time.get_ticks_msec()
	_shell_of = cat
	for old in [_shell, _frame]:
		if old != null and is_instance_valid(old):
			_panel.remove_child(old)
			old.queue_free()
	_tabs = null
	_head_text = null
	_banner_text = null
	_at = {}
	var S = _stash
	var design := UiDialog.DESIGN
	var crafter := cat == "crafter"
	var id: int = CRAFT if crafter else DIALOG
	var w: float = S._num(S._s(id, "CraftingContainers" if crafter else "ShopContainer"), "nWidth", 780.0)
	_at["panel"] = Vector2(w, design.y)
	_shell = S._box(_panel, Rect2(0, 0, w, design.y))
	_panel.move_child(_shell, _backing.get_index() + 1)
	var ws: Dictionary = S._s(id, "Crafting_wrapper" if crafter else "Shop_Items")
	var top: float = S._num(ws, "nTop", 70.0)
	var content: Rect2
	if crafter:                                          # 730 wide in the panel's middle
		var cw: float = S._num(ws, "nWidth", 730.0)
		content = Rect2((w - cw) * 0.5, top, cw, design.y - top - S._num(ws, "nBottom", 70.0))
	else:                                                # stretched: nLeft / nRight 23
		var l: float = S._num(ws, "nLeft", 23.0)
		content = Rect2(l, top, w - l - S._num(ws, "nRight", 23.0), design.y - top - S._num(ws, "nBottom", 70.0))
	_at["content"] = content
	var ground: Control = S._box(_shell, content)
	_ground = ground
	_tab_panel = null
	_tab_at = {}
	_tab_toggle = null
	_backing.visible = not S._plate(ground, int(S._num(ws, "snoTiledStyle", 787949)))   # ours: a flat dark ground when the plate cannot be drawn
	var cwd := content.size.x
	var chh := content.size.y
	var at := content.position
	# the currencies' bar
	var cs: Dictionary = S._s(id, "Crafting_CurrenciesContainer" if crafter else "CurrenciesContainer")
	var mh: float = S._num(cs, "nHeight", 45.0)
	var ml: float = S._num(cs, "nLeft", -2.0)
	var money := Rect2(ml, chh - S._num(cs, "nBottom", 1.0) - mh, cwd - ml - S._num(cs, "nRight", -4.0), mh)
	S._plate(S._box(ground, money), int(S._num(cs, "snoTiledStyle", 1309379)))
	_at["money"] = Rect2(at + money.position, money.size)
	if crafter:
		_shell_crafter(ground, content, money)
	else:
		_shell_vendor(ground, content)
	# the list's bar: a shop's Shop_list_scroll, a craftsman's CraftingItems_ScrollBox (both name no
	# width of their own: the style's)
	_bar_w = _dress_scroll(_scroll, S._s(id, "CraftingItems_ScrollBox" if crafter else "Shop_list_scroll"))
	# the frame over the parts: PanelTemplate_Framing about the panel's middle
	var fs: Dictionary = S._s(id, "Crafting_framing" if crafter else "Framing")
	var fw: float = S._num(fs, "nWidth", 830.0)
	var ft: float = S._num(fs, "nTop", 57.0)
	_frame = S._box(_panel, Rect2((w - fw) * 0.5, ft, fw, design.y - ft - S._num(fs, "nBottom", 48.0)))
	S._plate(_frame, int(S._num(fs, "snoTiledStyle", 600374)))
	for deco in ["FramingTopFiligree", "FramingBottomFiligree"]:
		var ds: Dictionary = S._s(WINDOWS, deco)
		var tex: Texture2D = S._img(ds, "hImageFrame")
		if tex != null:
			var dw: float = S._num(ds, "nWidth", 400.0)
			var dh: float = S._num(ds, "nHeight", 47.0)
			var dy: float = S._num(ds, "nTop", 3.0) if int(S._num(ds, "eVerticalAnchoring", 0)) == 0 else _frame.size.y - dh - S._num(ds, "nBottom", 4.0)
			S._picture(_frame, tex, Rect2((fw - dw) * 0.5, dy, dw, dh))
	S._make_close(_frame)                                # its press asks the chest's close_asked: connected to close()
	_panel.move_child(_frame, _tip.get_index() if _tip.get_parent() == _panel else -1)
	if Time.get_ticks_msec() - started >= 50:
		print("shop: the %s's shell made in %d ms" % [cat, Time.get_ticks_msec() - started])


func _shell_vendor(ground: Control, content: Rect2) -> void:
	var S = _stash
	var at := content.position
	var cwd := content.size.x
	var chh := content.size.y
	var vl: Dictionary = S._s(DIALOG, "VendorLeft")
	var lw: float = S._num(vl, "nWidth", 280.0)
	var lt: float = S._num(vl, "nTop", 4.0)
	var left := Rect2(0, lt, lw, chh - lt - S._num(vl, "nBottom", 215.0))
	var lbox: Control = S._box(ground, left)
	lbox.clip_contents = true                            # a plate's tile is wider than the column
	S._plate(lbox, int(S._num(vl, "snoTiledStyle", 601875)))
	var d := _left_details(lbox, lw, left.size.y)
	var origin := at + left.position
	for k in ["title", "sub", "note"]:
		_at[k] = Rect2(origin + (d[k] as Rect2).position, (d[k] as Rect2).size)
	_restock_made(_at["note"])
	# the list
	var sc: Dictionary = S._s(DIALOG, "Shop_scroll")
	var sw: float = S._num(sc, "nWidth", 442.0)
	var st: float = S._num(sc, "nTop", 14.0)
	var list := Rect2(cwd - S._num(sc, "nRight", 7.0) - sw, st, sw, chh - st - S._num(sc, "nBottom", 224.0))
	var lplate: Control = S._box(ground, list)
	lplate.clip_contents = true                          # the plate's tile is wider than the list
	S._plate(lplate, int(S._num(sc, "snoTiledStyle", 787949)))
	_at["list"] = Rect2(at + list.position, list.size)
	var ba: Dictionary = S._s(DIALOG, "Shop_BackgroundArt")
	var bl: float = S._num(ba, "nLeft", -7.0)
	var bt: float = S._num(ba, "nTop", -7.0)
	_at["art"] = Rect2(at + list.position + Vector2(bl, bt), Vector2(list.size.x - bl - S._num(ba, "nRight", 21.0), list.size.y - bt - S._num(ba, "nBottom", -1.0)))
	_art.modulate.a = S._num(ba, "dwAlpha", 50.0) / 255.0
	# the buy-back box and the divider over it
	var bb: Dictionary = S._s(DIALOG, "Shop_Buyback")
	var bh: float = S._num(bb, "nHeight", 180.0)
	_at["box"] = Rect2(at + Vector2(0, chh - S._num(bb, "nBottom", 40.0) - bh), Vector2(cwd, bh))
	_box_art.texture = S._img(bb, "hImageFrame")
	var bg: Dictionary = S._s(DIALOG, "buybackBag")
	_at["bag"] = Rect2((cwd - S._num(bg, "nWidth", 614.0)) * 0.5, S._num(bg, "nTop", 62.0), S._num(bg, "nWidth", 614.0), S._num(bg, "nHeight", 105.0))
	var dd: Dictionary = S._s(DIALOG, "BuybackDivider")
	if S._img(dd, "hImageFrame") != null:
		var dl: float = S._num(dd, "nLeft", 20.0)
		var dh: float = S._num(dd, "nHeight", 16.0)
		var panel: Vector2 = _at.panel
		S._picture(_shell, S._img(dd, "hImageFrame"), Rect2(dl, panel.y - S._num(dd, "nBottom", 278.0) - dh, panel.x - dl - S._num(dd, "nRight", 20.0), dh))


func _shell_crafter(ground: Control, content: Rect2, money: Rect2) -> void:
	var S = _stash
	var at := content.position
	var cwd := content.size.x
	var chh := content.size.y
	var y: float = S._num(S._s(CRAFT, "Crafter_Nav_tabs"), "nTop", 12.0)
	# the header: the craftsman's name on the plate Modal_Header (as the chest's title)
	var hs: Dictionary = S._s(CRAFT, "Header_Title")
	var fsz := int(S._num(hs, "dwFontSize", 30))
	var hh: float = fsz + 2.0 * S._num(hs, "flTextInsetY", 10.0) + 6.0
	var hl: float = S._num(hs, "nLeft", -7.0)
	var head: Control = S._box(ground, Rect2(hl, y, cwd - hl - S._num(hs, "nRight", -6.0), hh))
	S._plate(head, int(S._num(hs, "snoTiledStyle", 958521)))
	_head_text = S._label(int(S._num(hs, "snoFont", 174866)), fsz, S._color(hs, "rgbaForeground", Color.BLACK))
	_head_text.uppercase = S._num(hs, "bTextAllCaps", 1) != 0
	_head_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var tf: Font = S._font(int(S._num(hs, "snoFont", 174866)))
	if tf != null:                                       # by its base line, as ui_stash.gd _make_title (rule vendors.stash_title_cap)
		var asc := tf.get_ascent(fsz)
		_head_text.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		_head_text.position = Vector2(0, hh * 0.5 - asc + Rules.num("vendors.stash_title_cap", 0.7) * fsz * 0.5)
		_head_text.size = Vector2(head.size.x, asc + tf.get_descent(fsz))
	else:
		_head_text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	head.add_child(_head_text)
	for side in ["Crafting_Title_MetalAccent_Left", "Crafting_Title_MetalAccent_Right"]:
		var ds: Dictionary = S._s(CRAFT, side)
		var tex: Texture2D = S._img(ds, "hImageFrame")
		if tex != null:
			var dw: float = S._num(ds, "nWidth", 20.0)
			var dh: float = S._num(ds, "nHeight", 20.0)
			var right: bool = int(S._num(ds, "eHorizontalAnchoring", 0)) == 2
			S._picture(head, tex, Rect2(head.size.x - dw - S._num(ds, "nRight", 35.0) if right else S._num(ds, "nLeft", 35.0), (hh - dh) * 0.5, dw, dh))
	var hd: Dictionary = S._s(CRAFT, "CraftingLeft_HeaderDivider")
	var hdl: float = S._num(hd, "nLeft", 20.0)
	S._plate(S._box(ground, Rect2(hdl, y + S._num(hd, "nTop", 60.0), cwd - hdl - S._num(hd, "nRight", 20.0), S._num(hd, "nHeight", 18.0))), int(S._num(hd, "snoTiledStyle", 478966)))
	y += S._num(S._s(CRAFT, "Crafter_Left_Content"), "nHeight", 66.0)
	# the tabs' row and the divider under it
	var bgh: float = S._num(S._s(CRAFT, "Nav_Tabs_BG"), "nHeight", 70.0)
	var tab: Dictionary = S._s(CRAFT, "CrafterTab_Template")
	var th: float = S._num(tab, "nHeight", 46.0)
	_tabs = HBoxContainer.new()
	_tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	_tabs.add_theme_constant_override("separation", int(S._num(S._s(CRAFT, "Nav_Tabs_Container"), "nStackSpacing", 5.0)))
	_tabs.position = Vector2(0, y + bgh - S._num(S._s(CRAFT, "Nav_Tabs_StackPanel"), "nBottom", 6.0) - th)
	_tabs.size = Vector2(cwd, th)
	_tabs.set_meta("tab_size", Vector2(S._num(tab, "nWidth", 60.0), th))
	ground.add_child(_tabs)
	var td: Dictionary = S._s(CRAFT, "Nav_TabDivider")
	if S._img(td, "hImageFrame") != null:
		var tw: float = S._num(td, "nWidth", 730.0)
		S._picture(ground, S._img(td, "hImageFrame"), Rect2((cwd - tw) * 0.5, y + S._num(td, "nTop", 65.0), tw, S._num(td, "nHeight", 20.0)))
	y += bgh
	# the banner with the chosen tab's name
	var bn: Dictionary = S._s(WINDOWS, "BannerTemplate_ListTitle_Full")
	var bs: Dictionary = S._s(WINDOWS, "BannerTemplate_ListTitle_Full_Stack")
	var bh: float = S._num(bs, "nHeight", 55.0)
	var banner: Control = S._box(ground, Rect2(0, y, cwd, bh))
	S._plate(banner, int(S._num(bn, "snoTiledStyle", 513292)))
	for side in ["ListTitle_Decor_Left", "ListTitle_Decor_Right"]:
		var ds2: Dictionary = S._s(WINDOWS, side)
		if S._img(ds2, "hImageFrame") != null:
			var dw2: float = S._num(ds2, "nWidth", 22.0)
			S._picture(banner, S._img(ds2, "hImageFrame"), Rect2(0.0 if side.ends_with("Left") else cwd - dw2, 0, dw2, bh - S._num(ds2, "nBottom", 4.0)))
	var x: float = S._num(bs, "nLeft", 20.0)
	var bu: Dictionary = S._s(WINDOWS, "ListTitle_Icon_Bullet")
	if S._img(bu, "hImageFrame") != null:
		var bw: float = S._num(bu, "nWidth", 28.0)
		var bhh: float = S._num(bu, "nHeight", 28.0)
		S._picture(banner, S._img(bu, "hImageFrame"), Rect2(x, (bh - bhh) * 0.5, bw, bhh))
		x += bw + S._num(bs, "nStackSpacing", 2.0)
	var lt: Dictionary = S._s(WINDOWS, "ListTitle_Text")
	_banner_text = S._label(int(S._num(lt, "snoFont", 1302)), int(S._num(lt, "dwFontSize", 21)), S._color(lt, "rgbaForeground", Color(0.89, 0.88, 0.85)))
	_banner_text.position = Vector2(x + S._num(lt, "flTextPaddingL", 6.0), 0)
	_banner_text.size = Vector2(cwd - _banner_text.position.x - 30.0, bh)
	_banner_text.clip_text = true
	banner.add_child(_banner_text)
	y += bh
	# the tab's panel: the list, and the box of what the chosen row needs over the currencies' bar
	var mcn: Dictionary = S._s(CRAFT, "Crafter_Main_Content")
	var bottom := minf(chh - S._num(S._s(CRAFT, "CrafterContentContainer"), "nBottom", 40.0), money.position.y)
	var ms: Dictionary = S._s(CRAFT, "MaterialsSection_Template")
	var mh: float = S._num(ms, "nHeight", 180.0)
	var mx: float = S._num(ms, "nLeft", 2.0)
	_at["box"] = Rect2(at + Vector2(mx, bottom - mh), Vector2(cwd - mx - S._num(ms, "nRight", 2.0), mh))
	_box_art.texture = S._img(ms, "hImageFrame")
	var ll: float = S._num(mcn, "nLeft", 5.0)
	_at["list"] = Rect2(at + Vector2(ll, y), Vector2(cwd - ll - S._num(mcn, "nRight", 4.0), bottom - mh - y))
	_at["tab"] = Rect2(at + Vector2(0, y), Vector2(cwd, bottom - y))   # where a tab's own panel stands (_make_tab_panel)
	_at["box_art"] = S._img(ms, "hImageFrame")


# ---- a craftsman's tab: its own panel ----
#
# A tab's panel is a template of a dialog of its own (CrafterTabDefinition.hPanelTemplate:
# vendors.gd gives it as the service's panel_ui and panel_control): Crafting_RepairItems,
# Crafting_SalvageItems, Crafting_CraftItems, ... What is read of it, by what the controls are
# (so any tab's template that has such parts gets them):
#   the big picture of the ground      a window "*_BG" with a picture (Repair_BG, Salvage_BG)
#   the foot                           a bottom-anchored window with a picture (Footer_BG,
#                                      Salvage_Materials: 180 high) and its "*Divider"
#   the foot's heading                 the text "*MaterialsText"
#   the line that says what to do      the text "*Inventory_Text"
#   the buttons                        the buttons of TAB_BUTTONS in a "*ButtonContainer"
#   a recipe's row                     CraftingItems_ItemEntry_Button (the plate of its style,
#                                      nMinHeight), CraftingItem_ItemButton (the picture's box),
#                                      CraftingItem_ItemName, CraftingItem_RecipeCost
#   the left column                    the template's own nLeft (CraftItems_Template: 280) is
#                                      where the list starts; left of it stands Crafting_All's
#                                      Template_CraftingLeft_Container (the plate, the 3D scene
#                                      NOT DRAWN, LeftDetails_Template with the chosen recipe's name)
#   the anvil                          the check box "*Toggle_Cursor" under the line (its two
#                                      pictures): while it is pressed in, a click on a thing in
#                                      the bag or on the hero repairs it or takes it apart
#                                      (the list Salvage: "Zaznacz przycisk kowadła...", then
#                                      "Zaznacz przedmioty..."). The template has NO list of things.
# Ours: what a button does is the game's code, so TAB_BUTTONS names it for the buttons we can
# serve; "everything" in the salvage tab takes the qualities up to the rule
# vendors.salvage_all_max_quality; the junk button is not shown (nothing here marks a thing as
# junk). The click on a thing is caught here before the bag's window gets it (_input: the bag
# is another window's code); a thing dragged from the bag onto the window does the same. The
# quality buttons ask first with the list Salvage's own questions (UiStash.ask); a click on one
# thing does not ask (when the game asks "WarningItem" is its code's). The buttons stand at
# the record's nTop when the panel is as high as the record's, else they end over the foot.
const TAB_QUESTIONS := {"salvage_0": "SalvageAllNormalWarning", "salvage_1": "SalvageAllMagicWarning", "salvage_2": "SalvageAllRareWarning", "salvage_all": "SalvageAllWarning",
	# the gems' questions; HYPOTHESIS, by the words of the texts: "Magic" speaks of chipped gems,
	# "Rare" of the plain ones, "Flawless" of the flawless
	"gems_2": "SalvageAllMagicWarningGems", "gems_3": "SalvageAllRareWarningGems", "gems_4": "SalvageAllFlawlessWarningGems", "gems_all": "SalvageAllWarningGems"}
var _tab_toggle: Button = null                # the anvil: pressed in = things are picked in the bag
const TAB_BUTTONS := {"Repair_Equipped_Button": "repair_worn", "Repair_All_Button": "repair_all",
	"Salvage_Common_Button": "salvage_0", "Salvage_Magic_Button": "salvage_1", "Salvage_Rare_Button": "salvage_2", "Salvage_All_Button": "salvage_all",
	# the jeweller's Crafting_SalvageGems. HYPOTHESIS: the step each button speaks of, by its
	# name and the gems' record names (Gem_<kind>_02 chipped, _03 the plain one, _04 flawless)
	"Salvage_Chipped_Button": "gems_2", "Salvage_Standard_Button": "gems_3", "Salvage_Flawless_Button": "gems_4", "Salvage_AllGems_Button": "gems_all"}
var _tab_panel: Control = null
# A tab whose template has a slot for the thing worked on (<x>_Item_BG: Crafting_EnchantItems,
# Crafting_ImprintAspects): the thing is picked in the bag (a right click or a drop), its
# picture stands in the slot, and the list holds what may be done to it.
var _tab_slot_icon: TextureRect = null
var _tab_slot_line: Label = null
var _tab_slot_hint: Label = null              # the line over the list, shown with a thing in the slot
var _tab_slot_made: TextureRect = null        # the second slot: the thing as it will be
var _tab_at := {}                             # the places this tab changes: list, box, title, sub, row
var _tab_buttons: Array = []                  # [{button, what, text}]

# The tab's template, and in _tab_uid the dialog it is in. A template with no controls of
# its own that names another (hTemplate {snoUI, szControlName}: SalvageSigils_Template is
# Crafting_SalvageItems' one) is that other template.
var _tab_uid := -1
func _tab_template(s: Dictionary) -> Dictionary:
	var uid := int(s.get("panel_ui", -1))
	var h := int(s.get("panel_control", 0))
	for hop in 4:
		if uid <= 0 or h == 0:
			return {}
		var found := {}
		for tm in UiStash.record(storage, uid).get("tTemplates", []):
			if tm is Dictionary and UiDialog.name_hash(String(tm.get("szName", ""))) == h:
				found = tm
		if found.is_empty():
			return {}
		var other = _stash._s(uid, String(found.get("szName", ""))).get("hTemplate")
		# ui_stash.gd gives hTemplate as [dialog (0: this one), name hash]
		if not (found.get("arChildren", []) as Array).is_empty() or not (other is Array) or (other as Array).size() < 2:
			_tab_uid = uid
			return found
		uid = int(other[0]) if int(other[0]) > 0 else uid
		h = int(other[1])
	return {}


static func _walk(c: Dictionary, out: Array) -> void:
	out.append(c)
	for ch in c.get("arChildren", []):
		if ch is Dictionary:
			_walk(ch, out)


static func _under_buttons(c: Dictionary, under: bool, out: Dictionary) -> void:
	if under:
		out[String(c.get("szName", ""))] = true
	var deeper := under or _control_type(c) == "UIButtonStyle"
	for ch in c.get("arChildren", []):
		if ch is Dictionary:
			_under_buttons(ch, deeper, out)


static func _control_type(c: Dictionary) -> String:
	var st = c.get("ptInlineStyle")
	if st is Array and not (st as Array).is_empty() and st[0] is Dictionary:
		return String(st[0].get("__type", ""))
	return ""


func _make_tab_panel(s: Dictionary) -> void:
	if _tab_panel != null and is_instance_valid(_tab_panel):
		_tab_panel.get_parent().remove_child(_tab_panel)
		_tab_panel.queue_free()
	_tab_panel = null
	_tab_at = {}
	_tab_buttons = []
	_tab_toggle = null
	_tab_slot_icon = null
	_tab_slot_line = null
	_tab_slot_hint = null
	_tab_slot_made = null
	_codex_free()
	_stash.stop_asking()
	if _craft != null:
		_craft.close()
		_craft = null
	_buyback_title.visible = false
	_buyback_box.visible = true
	if _banner_text != null and is_instance_valid(_banner_text):
		(_banner_text.get_parent() as Control).visible = bool(s.get("show_header", true))
	if _shell_of != "crafter" or not _at.has("tab") or _ground == null or s.is_empty():
		return
	var tpl := _tab_template(s)
	if tpl.is_empty():
		return
	var S = _stash
	var uid := _tab_uid
	var area: Rect2 = _at.tab
	var origin: Vector2 = (_at.content as Rect2).position
	_tab_panel = S._box(_ground, Rect2(area.position - origin, area.size))
	_tab_panel.clip_contents = true
	if _works() and Rules.flag("vendors.work_templates", true) and _make_craft_tab(s, tpl, uid, area, origin):
		return
	var all: Array = []
	_walk(tpl, all)
	var bg := {}
	var foot := {}
	var divider := {}
	var line := {}
	var heading := {}
	var holder := {}
	var stack := {}
	var toggle := {}
	var toggle_gap := 8.0
	var buttons: Array = []
	var slot_f := {}
	var slot_hold := {}
	var slot_line := {}
	var slot_text := {}
	var in_button := {}                           # a button's own parts are no foot of the tab
	_under_buttons(tpl, false, in_button)
	var slot_made := {}
	var slot_made_line := {}
	var slot_hint := {}
	var slot_rows := {}
	for c in all:
		var n := String(c.get("szName", ""))
		var kind := _control_type(c)
		var f: Dictionary = S._s(uid, n)
		if n.ends_with("_Item_BG") and slot_f.is_empty():
			slot_f = f
		if n.ends_with("_Item_Container") and slot_hold.is_empty():
			slot_hold = f
		if n.ends_with("_Item_Line1") and slot_line.is_empty():
			slot_line = f
		if n.ends_with("_Item_Text") and slot_text.is_empty():
			slot_text = f
		if n.ends_with("_Item-Modified_BG") and slot_made.is_empty():
			slot_made = f
		if n.ends_with("_Item-Modified_Line1") and slot_made_line.is_empty():
			slot_made_line = f
		if n.ends_with("Affix_Instruction") and slot_hint.is_empty():
			slot_hint = f
		if n == "Affix_List" and slot_rows.is_empty():
			slot_rows = f
		var bottom_anchored: bool = int(S._num(f, "eVerticalAnchoring", 0)) == 2
		if n.ends_with("Divider") and bottom_anchored:
			if divider.is_empty():
				divider = f
		elif kind == "UIWindowStyle" and bottom_anchored and S._num(f, "hImageFrame", 0) > 0 and S._num(f, "nHeight", 0) > 0 and not in_button.has(n):
			if foot.is_empty():
				foot = f
		elif kind == "UIWindowStyle" and n.ends_with("_BG") and S._num(f, "hImageFrame", 0) > 0:
			if bg.is_empty():
				bg = f
		elif kind == "UITextStyle" and n.ends_with("Inventory_Text"):
			if line.is_empty():
				line = f
		elif kind == "UITextStyle" and n.ends_with("MaterialsText"):
			if heading.is_empty():
				heading = f
		elif kind == "UICheckBoxStyle" and n.ends_with("Toggle_Cursor"):
			if toggle.is_empty():
				toggle = f
				toggle_gap = S._num(S._s(uid, n.trim_suffix("Cursor") + "Container"), "nStackSpacing", 8.0)
		elif kind == "UIStackPanelStyle" and n.ends_with("Toggle_Container"):
			pass
		elif kind == "UIStackPanelStyle" and n.ends_with("ButtonContainer"):
			if holder.is_empty():
				holder = f
		elif kind == "UIStackPanelStyle" and stack.is_empty() and holder.is_empty() and line.is_empty():
			stack = f
		elif kind == "UIButtonStyle" and TAB_BUTTONS.has(n):
			buttons.append([n, f])
	var aw := area.size.x
	var ah := area.size.y
	var foot_top: float = (_at.box as Rect2).position.y - area.position.y   # the shell's own box, unless the tab brings its foot
	if not bg.is_empty():
		var bw: float = S._num(bg, "nWidth", aw)
		S._picture(_tab_panel, S._img(bg, "hImageFrame"), Rect2((aw - bw) * 0.5, 0, bw, S._num(bg, "nHeight", ah)))
	if not foot.is_empty():
		var fw: float = minf(aw, S._num(foot, "nWidth", aw))
		var fh: float = S._num(foot, "nHeight", 180.0)
		foot_top = ah - fh
		_tab_at["box"] = Rect2(area.position + Vector2((aw - fw) * 0.5, foot_top), Vector2(fw, fh))
		_box_art.texture = S._img(foot, "hImageFrame")
		if not heading.is_empty():
			_style_label(_buyback_title, heading)
			_buyback_title.text = S._text_by_hash(heading.get("hText"))
			_buyback_title.uppercase = S._num(heading, "bTextAllCaps", 0) != 0
			_buyback_title.visible = _buyback_title.text != ""
	if not divider.is_empty() and S._img(divider, "hImageFrame") != null:
		var dw: float = minf(aw, S._num(divider, "nWidth", aw))
		var dh: float = S._num(divider, "nHeight", 16.0)
		S._picture(_tab_panel, S._img(divider, "hImageFrame"), Rect2((aw - dw) * 0.5, ah - S._num(divider, "nBottom", 170.0) - dh, dw, dh))
	# the line and the buttons, down the middle
	var y: float = S._num(stack, "nTop", 0.0) + S._num(stack, "flTop", 0.0)
	var sw: float = minf(aw, S._num(stack, "nWidth", 440.0))
	if not line.is_empty():
		var l: Label = S._label(int(S._num(line, "snoFont", FONT)), int(S._num(line, "dwFontSize", PRICE_SIZE)), S._color(line, "rgbaForeground", DIM_COLOR))
		l.text = S._text_by_hash(line.get("hText"))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var lw: float = S._num(line, "nWidth", 300.0)
		var lh: float = S._num(line, "nHeight", 75.0)
		l.position = Vector2((aw - lw) * 0.5, maxf(0.0, y))
		l.size = Vector2(lw, lh)
		_tab_panel.add_child(l)
		y = maxf(0.0, y) + lh
	if not toggle.is_empty():
		var tb := Button.new()
		tb.toggle_mode = true
		tb.flat = true
		tb.focus_mode = Control.FOCUS_NONE
		for st in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
			tb.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		var tsz := Vector2(S._num(toggle, "nWidth", 95.0), S._num(toggle, "nHeight", 100.0))
		y += toggle_gap
		tb.position = Vector2((aw - tsz.x) * 0.5, y)
		tb.size = tsz
		var face: TextureRect = S._picture(tb, S._img(toggle, "hImageFrameUncheckedNormal"), Rect2(Vector2.ZERO, tsz))
		var off: Texture2D = S._img(toggle, "hImageFrameUncheckedNormal")
		var on: Texture2D = S._img(toggle, "hImageFrameCheckedNormal")
		tb.toggled.connect(func(down: bool): face.texture = on if down else off)
		S._sounds(tb, toggle)
		_tab_panel.add_child(tb)
		_tab_toggle = tb
		y += tsz.y
	y += S._num(stack, "nStackSpacing", 8.0)
	var list_bottom := foot_top
	if not buttons.is_empty():
		var gap: float = S._num(holder, "nStackSpacing", 8.0)
		var total := -gap
		var made: Array = []
		for e in buttons:
			var f: Dictionary = e[1]
			var b: Button = S._text_button(f, "")
			b.size = Vector2(minf(aw, S._num(f, "nWidth", 375.0)), maxf(S._num(f, "nMinHeight", 64.0), S._num(f, "nHeight", 0.0)))
			b.clip_text = true
			var what := String(TAB_BUTTONS[String(e[0])])
			b.pressed.connect(_tab_pressed.bind(what))
			made.append(b)
			_tab_buttons.append({"button": b, "what": what, "text": f.get("hText")})
			total += b.size.y + gap
		var by: float = minf(S._num(holder, "nTop", 540.0), foot_top - gap - total)
		list_bottom = by - gap
		for b in made:
			(b as Button).position = Vector2((aw - (b as Button).size.x) * 0.5, by)
			_tab_panel.add_child(b)
			by += (b as Button).size.y + gap
		# with the anvil the things are picked in the bag: no rows of ours
		_tab_at["list"] = Rect2(area.position + Vector2((aw - sw) * 0.5, y), Vector2(sw, 0.0 if _tab_toggle != null else maxf(0.0, list_bottom - y)))
		_write_tab_buttons()
	# the slot of the thing worked on, the line that asks for it above, the list under it
	if not slot_f.is_empty() and (String(s.get("kind", "")) in ["enchant", "imprint"] or (String(s.get("kind", "")) == "add_socket" and Rules.flag("vendors.socket_slot", true))):
		var ssz := Vector2(S._num(slot_f, "nWidth", 70.0), S._num(slot_f, "nHeight", 102.0))
		var sat := Rect2(Vector2((aw - ssz.x) * 0.5, S._num(slot_f, "nTop", 0.0)), ssz)
		S._picture(_tab_panel, S._img(slot_f, "hImageFrame"), sat)
		# 10: the slot's box keeps that much from the frame (the two unnamed fields of
		# <x>_Item-Box, both 10) - HYPOTHESIS that they are its margins
		_tab_slot_icon = S._picture(_tab_panel, null, sat.grow(-10.0))
		_tab_slot_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		# HYPOTHESIS (rule "vendors.slot_click_empties"): a click on the slot takes the thing
		# out of it; the thing itself never left the bag, the slot only points at it
		if Rules.flag("vendors.slot_click_empties", true):
			_tab_slot_icon.mouse_filter = Control.MOUSE_FILTER_PASS
			_tab_slot_icon.gui_input.connect(func(e: InputEvent):
				var mb := e as InputEventMouseButton
				if mb != null and mb.pressed and mb.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
					_slot_empty())
		if not slot_line.is_empty():
			var sl: Label = S._label(int(S._num(slot_line, "snoFont", FONT)), int(S._num(slot_line, "dwFontSize", PRICE_SIZE)), S._color(slot_line, "rgbaForeground", DIM_COLOR))
			sl.text = S._text_by_hash(slot_line.get("hText"))
			sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			sl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			var slw: float = S._num(slot_line, "nWidth", 300.0)
			var stop: float = S._num(slot_text, "nTop", S._num(slot_hold, "nTop", 0.0))
			sl.position = Vector2((aw - slw) * 0.5, stop)
			sl.size = Vector2(slw, maxf(0.0, sat.position.y - stop))
			_tab_panel.add_child(sl)
			_tab_slot_line = sl
		# the list: the template's container of the thing (Enchant_Item_Container holds the
		# lines to change), from under the slot. OURS for a template whose container holds no
		# list (the imprint's: the game opens the codex there).
		var ml: float = maxf(0.0, S._num(slot_hold, "nLeft", 0.0))
		var mr: float = maxf(0.0, S._num(slot_hold, "nRight", 0.0))
		var ltop: float = maxf(S._num(slot_hold, "nTop", 0.0), sat.end.y)
		var lbot: float = minf(foot_top, ah - S._num(slot_hold, "nBottom", 0.0))
		# the line above the list (ReplaceAffix_Instruction), then the list's own nTop
		if not slot_hint.is_empty():
			var hl: Label = _slot_label(slot_hint)
			var hh: float = _two_lines(slot_hint)
			hl.position = Vector2(ml, ltop)
			hl.size = Vector2(aw - ml - mr, hh)
			_tab_panel.add_child(hl)
			_tab_slot_hint = hl
			ltop += hh + S._num(slot_hold, "nStackSpacing", 0.0) + S._num(slot_rows, "nTop", 0.0)
		# the slot of the thing as it will be (<x>_Item-Modified_BG) with its line above;
		# the list ends over them
		if not slot_made.is_empty():
			var msz := Vector2(S._num(slot_made, "nWidth", 70.0), S._num(slot_made, "nHeight", 102.0))
			var mat := Rect2(Vector2((aw - msz.x) * 0.5 + S._num(slot_made, "nLeft", 0.0), S._num(slot_made, "nTop", 0.0)), msz)
			S._picture(_tab_panel, S._img(slot_made, "hImageFrame"), mat)
			_tab_slot_made = S._picture(_tab_panel, null, mat.grow(-10.0))
			_tab_slot_made.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			if String(s.get("kind", "")) == "imprint":
				_slot_tips(_tab_slot_icon, func(): return _imprint_on)
				_slot_tips(_tab_slot_made, _codex_preview)
			elif String(s.get("kind", "")) == "add_socket":
				_slot_tips(_tab_slot_icon, func(): return _socket_on)
				_slot_tips(_tab_slot_made, _socket_preview)
			var mtop := mat.position.y
			if not slot_made_line.is_empty():
				var ml2: Label = _slot_label(slot_made_line)
				var mh: float = _two_lines(slot_made_line)
				var mw: float = S._num(slot_made_line, "nWidth", 250.0)
				mtop -= mh
				ml2.position = Vector2((aw - mw) * 0.5, mtop)
				ml2.size = Vector2(mw, mh)
				_tab_panel.add_child(ml2)
			lbot = minf(lbot, mtop)
		if String(s.get("kind", "")) == "imprint" and Rules.flag("vendors.codex_window", true) and not (S._s(uid, "CodexOfPower_Button") as Dictionary).is_empty():
			# The button's holder is anchored to the middle of its group, which is stretched
			# with the template (Style_CrafterRightSide: eVerticalAnchoring 3), so the template's
			# nHeight is not the height it has on screen. HYPOTHESIS: that height is the one at
			# which the second slot's text stack (anchored to the bottom by nBottom, its parts
			# nStackSpacing apart) ends right over the second slot (anchored to the top by nTop).
			var mc: Dictionary = S._s(uid, "Imbue_Item-Modified_Container")
			var group_h: float = ah
			if not mc.is_empty() and not slot_made.is_empty():
				group_h = S._num(slot_made, "nTop", 0.0) - S._num(mc, "nStackSpacing", 0.0) + S._num(mc, "nBottom", 0.0)
			_make_codex_button(uid, aw, group_h)
			lbot = ltop                                  # the aspects are in the codex, no list here
		if String(s.get("kind", "")) == "add_socket":
			_make_pay(_socket_pay)
			lbot = ltop                                  # no list: the foot's button does the work
		if String(s.get("kind", "")) == "enchant" and Rules.flag("vendors.enchant_entries", true) and not (S._s(CRAFT, "Affix_Entry") as Dictionary).is_empty():
			_make_pay(_enchant_pay)
		if String(s.get("kind", "")) == "enchant" and Rules.flag("vendors.affix_list", true) and items.has_method("enchant_choices") and not (S._s(uid, "ViewPossibleAffixes_Button") as Dictionary).is_empty():
			_make_affix_button(uid, aw)
		_tab_at["list"] = Rect2(area.position + Vector2(ml, ltop), Vector2(aw - ml - mr, maxf(0.0, lbot - ltop)))
	# a list of recipes: the template's own nLeft is the left column's width
	var root: Dictionary = S._s(uid, String(tpl.get("szName", "")))
	var left: float = S._num(root, "nLeft", 0.0)
	if buttons.is_empty() and left > 0.0 and left < aw:
		var lc: Dictionary = S._s(CRAFT, "Template_CraftingLeft_Container")
		var lbox: Control = S._box(_tab_panel, Rect2(0, 0, left, foot_top))
		lbox.clip_contents = true
		S._plate(lbox, int(S._num(lc, "snoTiledStyle", 601875)))
		var d := _left_details(lbox, left, foot_top)
		_tab_at["title"] = Rect2(area.position + (d.title as Rect2).position, (d.title as Rect2).size)
		_tab_at["sub"] = Rect2(area.position + (d.sub as Rect2).position, (d.sub as Rect2).size)
		_tab_at["list"] = Rect2(area.position + Vector2(left, 0), Vector2(aw - left - S._num(root, "nRight", 0.0), foot_top))
	# a recipe's row, when the panel's dialog has the entry's template
	var eb: Dictionary = S._s(uid, "CraftingItems_ItemEntry_Button")
	var row_uid := uid
	if eb.is_empty() and Rules.flag("vendors.recipe_row_from_craft_items", true):
		# HYPOTHESIS: a panel with the shared list of recipes (Recipe_List, as
		# CraftSigils_Template has) and no entry of its own fills it with the entry of
		# Crafting_CraftItems 1532161, the one dialog that has CraftingItems_ItemEntry_Template
		var shared := false
		for c in all:
			shared = shared or String(c.get("szName", "")) == "Recipe_List"
		if shared:
			row_uid = CRAFT_ITEMS
			eb = S._s(row_uid, "CraftingItems_ItemEntry_Button")
	if not eb.is_empty():
		var ic: Dictionary = S._s(row_uid, "CraftingItem_ItemButton")
		var nm: Dictionary = S._s(row_uid, "CraftingItem_ItemName")
		var co: Dictionary = S._s(row_uid, "CraftingItem_RecipeCost")
		_tab_at["row"] = {"h": S._num(eb, "nMinHeight", 70.0), "icon": Vector2(S._num(ic, "nWidth", 50.0), S._num(ic, "nHeight", 50.0)), "icon_left": S._num(ic, "nLeft", 15.0),
			"text_left": S._num(nm, "nLeft", 70.0), "text_right": S._num(nm, "nRight", 15.0), "cost_right": S._num(co, "nRight", 16.0), "cost_bottom": S._num(co, "nBottom", 12.0),
			"cost_color": S._color(co, "rgbaForeground", GOLD_COLOR), "name_color": S._color(eb, "rgbaForeground", TEXT_COLOR),
			"plate": _stash.tiled_box(int(S._num(eb, "snoBtnTiledStyleNormal", 0)))}


# Tempering, masterworking, the cube: ui_craft_tabs.gd draws the tab's template whole. A tab with no
# header (arCrafterTabs.bShowHeader 0, the cube's) has the banner's room too: its template, 916 high,
# then ends where Crafter_ContentsWrapper does. The cube pays by a button of its own, the others in
# the foot.
const CraftTabs := preload("res://viewer/ui_craft_tabs.gd")
var _craft = null
func _make_craft_tab(s: Dictionary, tpl: Dictionary, uid: int, area: Rect2, origin: Vector2) -> bool:
	var kind := String(s.get("kind", ""))
	if not bool(s.get("show_header", true)):
		var up: float = area.position.y - ((_banner_text.get_parent() as Control).position.y + origin.y)
		area = Rect2(area.position - Vector2(0, up), Vector2(area.size.x, (_at.content as Rect2).end.y - area.position.y + up))
		_put(_tab_panel, Rect2(area.position - origin, area.size))
		_ground.move_child(_tab_panel, 0)                # the currencies' bar stands over its foot
	_craft = CraftTabs.new(self, kind)
	if not _craft.make(_tab_panel, area.size, uid, String(tpl.get("szName", ""))):
		_craft = null
		return false
	_tab_at["list"] = Rect2(area.position, Vector2.ZERO)
	if kind == "cube":
		_buyback_box.visible = false
	else:
		_make_pay(func(): _craft._do(_craft._work()))
	return true


# The buttons' texts (a "{s1}" in the record's text is the price) and whether they can be pressed.
func _write_tab_buttons() -> void:
	var have := int(inventory.gold())
	for e in _tab_buttons:
		var b: Button = e.button
		if not is_instance_valid(b):
			continue
		var what := String(e.what)
		if what.begins_with("repair"):
			var cost := 0
			for inst in _tab_things(what):
				cost += int(vendors.repair_cost(inst))
			b.text = _stash._text_by_hash(e.text, {"s1": _number(cost)})   # "Wyposażone: {s1}"
			b.disabled = cost <= 0 or cost > have
		else:
			b.text = _stash._text_by_hash(e.text)
			# HYPOTHESIS: a panel drawn by the gear's template speaks of its own things by
			# the craftsmen's texts <word>Common / Sacred / Ancestral / All (list 270735:
			# SigilCommon "Zwykłe", SigilSacred, SigilAncestral, SigilAll "Wszystkie klucze")
			var word := _panel_word()
			var tail := String({"salvage_0": "Common", "salvage_1": "Sacred", "salvage_2": "Ancestral", "salvage_all": "All"}.get(what, ""))
			if word != "" and tail != "":
				var own := GameText.plain(String(storage.text(270735, word + tail)))
				if own != "":
					b.text = own
			b.disabled = _tab_things(what).is_empty()


# The word a salvage panel's name ends with when it is neither the gear's nor the gems'
# ("Sigil" of Crafting_SalvageSigils), "" else or when the rule is off.
func _panel_word() -> String:
	var panel := String(storage.sno_info(int(_service.get("panel_ui", -1))).get("name", ""))
	if not Rules.flag("vendors.gear_salvage_by_buttons", true) or not panel.begins_with("Crafting_Salvage") or panel in ["Crafting_SalvageItems", "Crafting_SalvageGems"]:
		return ""
	return panel.trim_prefix("Crafting_Salvage").trim_suffix("s")


# What a button of a tab works on: the worn things that want repair, all that want it, or the
# bag's cells (their numbers) of a quality that give something when taken apart.
# What the thing gives at the tab shown. A tab that names the type it takes apart
# (CrafterTabDefinition.snoSalvageableItemType) takes no other thing. HYPOTHESIS: gear is taken
# apart only at a tab whose template has the buttons of gear's rarities (TAB_BUTTONS: the
# smith's); the jeweller's Crafting_SalvageGems and the occultist's Crafting_SalvageSigils have
# other buttons or none, their records name no type, and what their things give is the server's.
func _salvages(inst: Dictionary) -> Array:
	var only := int(_service.get("salvage_type", -1))
	if only > 0 and int(items.item(int(inst.get("sno", 0))).get("type", -1)) != only:
		return []
	# HYPOTHESIS (the same rule): a tab whose panel is neither the gear's nor the gems'
	# (Crafting_SalvageSigils, drawn by the gear's template) takes apart only the things its
	# dialog's name speaks of: "Sigils" -> an item or type record with "Sigil" in its name.
	var panel := String(storage.sno_info(int(_service.get("panel_ui", -1))).get("name", ""))
	if Rules.flag("vendors.gear_salvage_by_buttons", true) and panel.begins_with("Crafting_Salvage") and not (panel in ["Crafting_SalvageItems", "Crafting_SalvageGems"]):
		var word := panel.trim_prefix("Crafting_Salvage").trim_suffix("s")
		var its: Dictionary = items.item(int(inst.get("sno", 0)))
		var names := String(storage.sno_info(int(inst.get("sno", 0))).get("name", "")) + " " + String(storage.sno_info(int(its.get("type", -1))).get("name", ""))
		if word == "" or not names.contains(word):
			return []
	if Rules.flag("vendors.gear_salvage_by_buttons", true) and _tab_panel != null and is_instance_valid(_tab_panel):
		var gear := false
		var gems := false
		for e in _tab_buttons:
			gear = gear or String(e.what).begins_with("salvage_")
			gems = gems or String(e.what).begins_with("gems_")
		var gem: bool = vendors.gem_step(inst) > 0
		if (gem and not gems) or (not gem and not gear):
			return []
	return vendors.salvage_yield(inst)


# The bag's tab the things of a button (or of the open tab) lie in: gems among the socketables.
func _salvage_tab(what := "") -> int:
	if _panel_word() != "":
		# a panel of other things (sigils): the bag's tab the first of them lies in
		for t in inventory.TABS:
			for held in inventory.cells(int(t)):
				if not (held as Dictionary).is_empty() and not _salvages(held).is_empty():
					return int(t)
		return int(inventory.TAB_GEAR)
	var gems := what.begins_with("gems_")
	if what == "":
		for e in _tab_buttons:
			gems = gems or String(e.what).begins_with("gems_")
	return int(inventory.TAB_SOCKETABLES) if gems else int(inventory.TAB_GEAR)


func _tab_things(what: String) -> Array:
	var out: Array = []
	if what == "repair_all":
		return vendors.repairable(inventory)
	if what == "repair_worn":
		for slot in inventory.equipped:
			var inst = inventory.equipped[slot]
			if inst is Dictionary and int(vendors.repair_cost(inst)) > 0:
				out.append(inst)
		return out
	if what.begins_with("gems_"):
		var stones: Array = inventory.cells(_salvage_tab(what))
		for i in stones.size():
			var stone: Dictionary = stones[i]
			if stone.is_empty() or _salvages(stone).is_empty():
				continue
			if what == "gems_all" or what == "gems_%d" % int(vendors.gem_step(stone)):
				out.append(i)
		return out
	var top := Rules.whole("vendors.salvage_all_max_quality", 6)
	var cells: Array = inventory.cells(_salvage_tab(what))
	for i in cells.size():
		var inst: Dictionary = cells[i]
		if inst.is_empty() or _salvages(inst).is_empty():
			continue
		var q := int(inst.get("quality", 0))
		if (what == "salvage_all" and q <= top) or what == "salvage_%d" % q:
			out.append(i)
	return out


func _tab_pressed(what: String) -> void:
	if _tab_things(what).is_empty():
		return
	if TAB_QUESTIONS.has(what):
		var title := GameText.plain(String(storage.text(vendors.SALVAGE_TEXTS, "SalvageAllWarningTitle")))
		var question := GameText.plain(String(storage.text(vendors.SALVAGE_TEXTS, String(TAB_QUESTIONS[what]))))
		if _panel_word() != "":                           # SalvageAllNormalWarningSigils
			var own_q := GameText.plain(String(storage.text(vendors.SALVAGE_TEXTS, String(TAB_QUESTIONS[what]) + _panel_word() + "s")))
			question = own_q if own_q != "" else question
		if question != "":
			_stash.ask(_root, title, question, _tab_do.bind(what))
			return
	_tab_do(what)


func _tab_do(what: String) -> void:
	_settle()
	var things := _tab_things(what)
	if things.is_empty():
		return
	if what == "repair_all":
		if vendors.repair_all(inventory) == "":
			did.emit("repair_all", things[0] if things[0] is Dictionary else {})
	elif what == "repair_worn":
		var mended := 0
		for inst in things:
			if vendors.repair(inventory, inst) != "":
				break
			mended += 1
		if mended > 0:
			did.emit("repair_all", things[0])
	else:
		var gains := {}
		var last := {}
		things.reverse()                                 # from the last cell: the cells before keep their numbers
		for i in things:
			var gone: Dictionary = inventory.cell(_salvage_tab(what), int(i))
			var res: Dictionary = vendors.salvage(inventory, _salvage_tab(what), int(i))
			if res.has("error"):
				continue
			last = gone
			for g in res.get("given", []):
				gains[String(g.name)] = int(gains.get(String(g.name), 0)) + int(g.count)
		if not last.is_empty():
			did.emit("salvage", last)
			_say(actor, "salvaged")
			_pick_service(_service)
			_show_gains(gains)
			return
	_tip.visible = false
	_refresh_money()
	_pick_service(_service)


# A thing picked for the open tab (the anvil pressed in and a click on it, or a drop on the
# window): `slot` of the hero, or the bag's `tab` and `index`. True when something was done.
func _tab_take(slot: String, tab: int, index: int) -> bool:
	_settle()
	var kind := String(_service.get("kind", ""))
	if kind == "repair":
		var inst = inventory.equipped.get(slot) if slot != "" else inventory.cell(tab, index)
		if not (inst is Dictionary) or (inst as Dictionary).is_empty() or vendors.repair(inventory, inst) != "":
			return false
		did.emit("repair", inst)
		_refresh_money()
		_write_tab_buttons()
		return true
	if kind == "add_socket" and _tab_slot_icon != null and is_instance_valid(_tab_slot_icon):
		var into = inventory.equipped.get(slot) if slot != "" else inventory.cell(tab, index)
		if not (into is Dictionary) or (into as Dictionary).is_empty() or int((into as Dictionary).get("sockets", 0)) >= int(items.max_sockets(into)):
			return false
		_socket_on = into
		_fill_things()
		_layout()
		return true
	if _works():
		var on = inventory.equipped.get(slot) if slot != "" else inventory.cell(tab, index)
		if not (on is Dictionary) or not vendors.crafting.takes_in(_service, on):
			return false
		_work_on = on
		_fill_things()
		_layout()
		return true
	if kind in ["enchant", "imprint", "unsocket"]:
		var thing = inventory.equipped.get(slot) if slot != "" else inventory.cell(tab, index)
		if not (thing is Dictionary) or (thing as Dictionary).is_empty():
			return false
		if kind == "unsocket":
			# OURS: the first gem of the thing is taken out; a thing with more is picked again
			var set_gems: Array = (thing as Dictionary).get("gems", [])
			for i in set_gems.size():
				if int(set_gems[i]) > 0:
					if vendors.unsocket(_service, inventory, thing, i, _level()) != "":
						return false
					did.emit("unsocket", thing)
					_say(actor, "crafted")
					_refresh_money()
					_fill_things()
					_layout()
					return true
			return false
		if kind == "enchant" and not vendors.enchant_choices(thing).is_empty():
			_enchant_on = thing
		elif kind == "imprint" and not vendors.imprint_choices(thing).is_empty():
			_imprint_on = thing
		else:
			return false
		_fill_things()
		_layout()
		return true
	if kind == "salvage" and slot == "" and tab == _salvage_tab():
		var gone: Dictionary = inventory.cell(tab, index)
		if gone.is_empty() or _salvages(gone).is_empty():
			return false
		var res: Dictionary = vendors.salvage(inventory, tab, index)
		if res.has("error"):
			return false
		var gains := {}
		for g in res.get("given", []):
			gains[String(g.name)] = int(gains.get(String(g.name), 0)) + int(g.count)
		did.emit("salvage", gone)
		_say(actor, "salvaged")
		_write_tab_buttons()
		_show_gains(gains)
		return true
	return false


# The anvil pressed in: a press of the left button over a cell of the bag or a slot of the
# hero (a control with slot, tab and index: ui_inventory.gd's ItemCell) is the tab's, not the
# bag's.
func _input(e: InputEvent) -> void:
	if e is InputEventMouse:
		_mouse_at = (e as InputEventMouse).position
	if visible and _tip != null and storage != null and UiDialog.tip_wheel(e, [_tip], get_global_rect(), size.y / UiDialog.DESIGN.y, storage):
		get_viewport().set_input_as_handled()
		return
	var mb := e as InputEventMouseButton
	if mb == null or not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT or not visible:
		return
	if _tab_toggle == null or not is_instance_valid(_tab_toggle) or not _tab_toggle.button_pressed or _stash.asking() != null:
		return
	var c: Node = get_viewport().gui_get_hovered_control()
	while c != null and not ("slot" in c and "tab" in c and "index" in c):
		c = c.get_parent()
	if c == null or is_ancestor_of(c):
		return
	get_viewport().set_input_as_handled()
	_tab_take(String(c.slot), int(c.tab), int(c.index))


# What a taking apart gave, in the foot's box under its heading: "n × name" a line.
func _show_gains(gains: Dictionary) -> void:
	for ch in _detail.get_children():
		_detail.remove_child(ch)
		ch.queue_free()
	for n in gains:
		var l := _label(PRICE_SIZE, TEXT_COLOR)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.text = "%d × %s" % [int(gains[n]), String(n)]
		_detail.add_child(l)


# StyleWindows' LeftDetails_Template in a left column `lw` wide and `h` high: its pictures and
# plate are drawn in `lbox`; returns where the name, the second line and the note stand
# ({title, sub, note}: places in the column).
var _sign: TextureRect = null                 # the round sign of the left column
var _sign_own: Texture2D = null               # ... as the control's own record has it

func _left_details(lbox: Control, lw: float, h: float) -> Dictionary:
	var S = _stash
	var dy: float = S._num(S._s(WINDOWS, "LeftDetails_Template"), "nTop", 318.0)
	var mc: Dictionary = S._s(WINDOWS, "LeftDetails_MainContainer")
	var main := Rect2(0, dy + S._num(mc, "nTop", 10.0), lw, S._num(mc, "nHeight", 130.0))
	if S._img(mc, "hImageFrame") != null:
		S._picture(lbox, S._img(mc, "hImageFrame"), main)
	var td: Dictionary = S._s(WINDOWS, "LeftDetails_TopDeco")
	if S._img(td, "hImageFrame") != null:
		S._picture(lbox, S._img(td, "hImageFrame"), Rect2(0, dy, lw, S._num(td, "nHeight", 24.0)))
	var ex: Dictionary = S._s(WINDOWS, "LeftDetails_ExtraContent")
	var et: float = dy + S._num(ex, "nTop", 138.0)
	if h > et:
		S._plate(S._box(lbox, Rect2(0, et, lw, h - et)), int(S._num(ex, "snoTiledStyle", 1345861)))
	var bd: Dictionary = S._s(WINDOWS, "LeftDetails_BottomDeco")
	if S._img(bd, "hImageFrame") != null:
		S._picture(lbox, S._img(bd, "hImageFrame"), Rect2(0, dy + S._num(bd, "nTop", 122.0), lw, S._num(bd, "nHeight", 110.0)))
	# the round sign under it: BottomDeco_CircleContainer with CircleContainer_Icon, whose own
	# picture is GlobalServiceNPCData.hDefaultVendorLogo; a vendor's hLogoImage takes its place
	var cc: Dictionary = S._s(WINDOWS, "BottomDeco_CircleContainer")
	var ci: Dictionary = S._s(WINDOWS, "CircleContainer_Icon")
	var csz := Vector2(S._num(cc, "nWidth", 160.0), S._num(cc, "nHeight", 160.0))
	var cat := Vector2((lw - csz.x) * 0.5, dy + S._num(bd, "nTop", 122.0) + S._num(cc, "nTop", 0.0))
	if S._img(cc, "hImageFrame") != null:
		S._picture(lbox, S._img(cc, "hImageFrame"), Rect2(cat, csz))
	_sign_own = S._img(ci, "hImageFrame")
	var isz := Vector2(S._num(ci, "nWidth", 160.0), S._num(ci, "nHeight", 160.0))
	_sign = S._picture(lbox, _sign_own, Rect2(cat + (csz - isz) * 0.5, isz))
	# the name, the divider, the second line: a stack in the middle of the main picture
	var tl: Dictionary = S._s(WINDOWS, "LeftDetails_Type_Label")
	var tt: Dictionary = S._s(WINDOWS, "LeftDetails_Type_Text")
	var dv: Dictionary = S._s(WINDOWS, "LeftDetails_InfoDivider")
	var h1: float = S._num(tl, "nMinHeight", 30.0)
	var h2: float = S._num(dv, "nHeight", 18.0)
	var h3: float = S._num(tt, "nMinHeight", 30.0)
	var y0 := main.position.y + (main.size.y - h1 - h2 - h3) * 0.5
	if S._img(dv, "hImageFrame") != null:
		var dw: float = S._num(dv, "nWidth", 200.0)
		S._picture(lbox, S._img(dv, "hImageFrame"), Rect2((lw - dw) * 0.5, y0 + h1, dw, h2))
	_style_label(_title, tl)
	_style_label(_subtitle, tt)
	var nt: float = et + S._num(S._s(WINDOWS, "ExtraContentStack"), "nTop", 267.0)
	return {"title": Rect2(Vector2(S._num(tl, "nLeft", 10.0), y0), Vector2(lw - S._num(tl, "nLeft", 10.0) - S._num(tl, "nRight", 10.0), h1)),
		"sub": Rect2(Vector2(S._num(tt, "nLeft", 2.0), y0 + h1 + h2), Vector2(lw - S._num(tt, "nLeft", 2.0) - S._num(tt, "nRight", 2.0), h3)),
		"note": Rect2(Vector2(10, nt), Vector2(lw - 20, maxf(30.0, h - nt)))}


# A label of ours takes a record's text style (font, size, colour); centred, as the stack is.
func _style_label(l: Label, s: Dictionary) -> void:
	var S = _stash
	var f: Font = S._font(int(S._num(s, "snoFont", FONT)))
	if f != null:
		l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", int(S._num(s, "dwFontSize", NAME_SIZE)))
	l.add_theme_color_override("font_color", S._color(s, "rgbaForeground", TEXT_COLOR))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.clip_text = true


func _put(c: Control, r: Rect2) -> void:
	c.position = r.position
	c.size = r.size


func _layout() -> void:
	if _root == null:
		return
	var k := size.y / UiDialog.DESIGN.y if size.y > 0 else 1.0
	_root.scale = Vector2(k, k)
	_root.size = Vector2(size.x / k, UiDialog.DESIGN.y)
	if _at.is_empty():
		return
	var crafter := _shell_of == "crafter"
	_panel.position = Vector2.ZERO
	_panel.size = _at.panel
	_put(_backing, _at.content)
	var list: Rect2 = _tab_at.get("list", _at.list)
	_art.visible = _at.has("art")
	if _at.has("art"):
		_put(_art, _at.art)
	var names: Dictionary = _tab_at if _tab_at.has("title") else _at
	_title.visible = names.has("title")
	_subtitle.visible = names.has("sub")
	if names.has("title"):
		_put(_title, names.title)
		_put(_subtitle, names.sub)
	var money: Rect2 = _at.money
	_gold.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_put(_gold, Rect2(money.position + Vector2(17, 0), money.size - Vector2(34, 0)))   # 17: PanelStyle_Currencies_Stack's left margin
	_side.visible = false
	if _at.has("note"):
		_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_put(_note, _at.note)
	else:
		# ours: a craftsman's note is the list's last line
		var nh := 40.0 if _note.text != "" else 0.0
		list.size.y -= nh
		_put(_note, Rect2(list.position + Vector2(12, list.size.y), Vector2(list.size.x - 24, nh)))
	_put(_scroll, list)
	var box: Rect2 = _tab_at.get("box", _at.box)
	_put(_buyback_box, box)
	_place_pay(box)
	_buyback_title.position = Vector2(0, 12)
	_buyback_title.size = Vector2(box.size.x, 40)
	var under_title := 40.0 if crafter and _buyback_title.visible else 0.0
	if _at.has("bag"):
		_put(_buyback_row, _at.bag)
	_detail.position = Vector2(20, 12 + under_title)
	_detail.size = Vector2(box.size.x - 40, box.size.y - 24 - under_title)
	for r in _rows.get_children():
		if r is Row:
			_size_row(r, list.size.x - maxf(12.0, _bar_w))    # ours: the bar's lane is kept free also when it is hidden
	# the list's box counts its range anew: seen keeping the range of a smaller box it once was
	# (44 of 44 with rows 884 high in a box of 634), so a long list did not move
	# (a sort asked here, in the same frame, did not help; one asked a frame later did)
	if _tab_slot_icon != null and is_instance_valid(_tab_slot_icon) and _rows.get_child_count() > 0:
		# a slot tab's list ends on a whole row
		var rh: float = (_rows.get_child(0) as Control).get_combined_minimum_size().y + float(_rows.get_theme_constant("separation"))
		if rh > 0.0 and list.size.y >= rh:
			list.size.y = floor((list.size.y + float(_rows.get_theme_constant("separation"))) / rh) * rh
		_put(_scroll, list)
	_sort_list_later()


# A row of the list: Shop_ListItem's parts. shop_item_Icon: nLeft 9, nTop 7, 60 x 90; the texts
# start at shop_item_stack.nLeft 80; ours: the row's height (the icon and its margins).
var _list_sort_asked := false
func _sort_list_later() -> void:
	if _list_sort_asked or not is_inside_tree():
		return
	_list_sort_asked = true
	for i in 2:
		await get_tree().process_frame
	_list_sort_asked = false
	if _scroll != null and is_instance_valid(_scroll):
		_scroll.notification(Container.NOTIFICATION_SORT_CHILDREN)


func _size_row(r: Row, w: float) -> void:
	if _tab_at.has("row"):
		# a recipe's row as the tab's own template lays it (_make_tab_panel)
		var e: Dictionary = _tab_at.row
		var h := float(e.h)
		var isz: Vector2 = e.icon
		r.custom_minimum_size = Vector2(w, h)
		r.size = r.custom_minimum_size
		r.icon.position = Vector2(float(e.icon_left), (h - isz.y) * 0.5)
		r.icon.size = isz
		var tw: float = w - float(e.text_left) - float(e.text_right)
		r.name_label.position = Vector2(float(e.text_left), 0)
		r.name_label.size = Vector2(tw, h * 0.5)
		r.price_label.position = Vector2(float(e.text_left), h * 0.5)
		r.price_label.size = Vector2(w - float(e.text_left) - float(e.cost_right), h * 0.5 - float(e.cost_bottom))
		r.needs_label.position = r.price_label.position
		r.needs_label.size = Vector2(tw * 0.75, h * 0.5 - float(e.cost_bottom))   # ours: the materials on the cost's line
		if e.plate != null:
			r.back.add_theme_stylebox_override("panel", e.plate)
		return
	var ih := _n("shop_item_Icon", "nHeight", 90.0)
	var iw := _n("shop_item_Icon", "nWidth", 60.0)
	var top := _n("shop_item_Icon", "nTop", 7.0)
	var left := _n("shop_item_Icon", "nLeft", 9.0)
	var text_at := _n("shop_item_stack", "nLeft", 80.0)
	r.custom_minimum_size = Vector2(w, ih + 2.0 * top)
	r.size = r.custom_minimum_size
	r.icon.position = Vector2(left, top)
	r.icon.size = Vector2(iw, ih)
	r.name_label.position = Vector2(text_at, top)
	r.name_label.size = Vector2(w - text_at - 10.0, ih * 0.62)
	r.price_label.position = Vector2(text_at, top + ih * 0.62)
	r.price_label.size = Vector2(w - text_at - 10.0, ih * 0.38)
	# ours: the materials take the line's left, the gold keeps its right end (a quarter of the line)
	r.needs_label.position = r.price_label.position
	r.needs_label.size = Vector2((w - text_at - 10.0) * 0.75, ih * 0.38)


func _new_row(payload: Dictionary) -> Row:
	var r := Row.new()
	r.screen = self
	r.payload = payload
	var f := dlg.font(FONT)
	for l in [r.name_label, r.price_label, r.needs_label]:
		if f != null:
			(l as Label).add_theme_font_override("font", f)
	r.name_label.add_theme_font_size_override("font_size", NAME_SIZE)
	r.price_label.add_theme_font_size_override("font_size", PRICE_SIZE)
	r.price_label.add_theme_color_override("font_color", GOLD_COLOR)
	r.needs_label.add_theme_font_size_override("font_size", PRICE_SIZE)
	r.needs_label.add_theme_color_override("font_color", TEXT_COLOR)
	var sb := StyleBoxFlat.new()                         # ours: the row's ground (the game's is a StyleButtons style)
	sb.bg_color = Color(0.1, 0.09, 0.08, 0.75)
	sb.border_color = Color(0.3, 0.26, 0.2, 0.8)
	sb.set_border_width_all(1)
	r.back.add_theme_stylebox_override("panel", sb)
	return r


# ---- opening ----

func is_open() -> bool:
	return visible


## Opens the screen for a person of service. A healer has none: it heals and the signal healed
## carries what vendors.heal gave. Returns false when the actor offers nothing or is locked.
## `service_kind`: for a craftsman, the tab to stand on instead of the first ("repair",
## "salvage", "craft", ...).
## `even_locked`: for pictures only (--shop-open), the window of a person the records still keep
## closed for this hero (the jeweller before level 20).
## Turns a part of what the worker read ahead into textures and fonts (ui_stash.gd adopt): the
## play calls it frame by frame after the warm-up, so the first window does not pay for it.
## True when nothing is left.
func take_read_ahead(budget_usec: int) -> bool:
	return dlg == null or UiStash.adopt(dlg, budget_usec)


## Lets go of the rows' pictures while the screen is closed (each holds its whole sheet); they are
## cut anew at the next opening.
func let_go_pictures() -> void:
	if not visible:
		_icons.clear()
		_clear_rows()


func open(actor_sno: int, seed := -1, service_kind := "", even_locked := false) -> bool:
	if vendors == null or _root == null:
		return false
	if service_kind == "" and _unread(actor_sno):
		return _open_unread(actor_sno, even_locked)
	_settle()
	var ta := Time.get_ticks_msec()
	UiStash.adopt(dlg)                                   # the pictures and fonts the worker read ahead (nothing when none)
	var tb := Time.get_ticks_msec()
	var cat: String = vendors.category(actor_sno)
	if cat == "" or not (even_locked or vendors.unlocked(actor_sno)):
		return false
	if Time.get_ticks_msec() - ta >= 50:
		print("shop: before the screen: the read-ahead pictures taken in %d ms, the person's records in %d ms" % [tb - ta, Time.get_ticks_msec() - tb])
	if cat == "healer":
		var res: Dictionary = vendors.heal(actor_sno, inventory)
		_say(actor_sno, "greeting")
		healed.emit(res)
		return not res.is_empty()
	if cat != "vendor" and cat != "crafter" and cat != "stash":
		return false                                     # stable, wardrobe: screens not made here
	_waits = 0
	actor = actor_sno
	_opened_seed = seed
	restock = seed if seed >= 0 else int(vendors.restock_seed(actor_sno))   # no seed given: the goods of this period of play
	_service = {}
	_recipe = {}
	visible = true
	var t0 := Time.get_ticks_msec()
	_fill()
	if service_kind != "":
		for one in vendors.services(actor_sno):
			if String(one.get("kind", "")) == service_kind and (even_locked or bool(one.get("unlocked", true))):
				_pick_service(one)
				break
	var t1 := Time.get_ticks_msec()
	opened.emit(actor_sno)
	var t2 := Time.get_ticks_msec()
	_say(actor_sno, "greeting")                          # the last: the worker may have to read it, and the bag would wait for that
	# for finding what an opening waits for: the screen's own filling, then those who listen
	# (the bag beside it, the sound)
	if Time.get_ticks_msec() - t0 >= 50:
		print("shop: actor %d opened in %d ms (the screen %d ms, the listeners of `opened` %d ms, the greeting's talk %d ms)" % [actor_sno, Time.get_ticks_msec() - t0, t1 - t0, t2 - t1, Time.get_ticks_msec() - t2])
	return true


# A CRAFTSMAN WHOSE DATA IS NOT READ YET (the hero ran up to him before the reading ahead was done,
# prologue.gd _look_for_service): the window opens at once with what is known, the bag beside it, and
# his tabs and list come when the worker has read them (vendors.read_crafter, the first tab's
# panel). OURS as a whole: the game has its records at hand. `_waits`: 0 no, 1 to be read, 2 being
# read, 3 read (the pictures become textures, then the window is filled).
var crafters_read := false                    # every craftsman's data is read (the prologue says so)
var _read_for := {}                           # the craftsmen read by this window
var _waits := 0
var _waits_from := 0
var _panel_at := {}
func _unread(actor_sno: int) -> bool:
	return not crafters_read and not _read_for.has(actor_sno) and _game() != null and vendors.knows_service(actor_sno) \
		and vendors.category(actor_sno) == "crafter" and Rules.flag("vendors.open_unread", false)


func _open_unread(actor_sno: int, even_locked: bool) -> bool:
	if not even_locked:
		if not vendors.knows_unlocked(actor_sno):
			_settle()
		if not vendors.unlocked(actor_sno):
			return false
	actor = actor_sno
	_opened_seed = -1
	restock = 0
	_service = {}
	_recipe = {}
	_waits = 1
	_waits_from = Time.get_ticks_msec()
	_panel_at = {}
	_stash.close()
	_panel.visible = true
	if _shell_of != "crafter":                           # another kind's ground: the plain one until this one's is made
		_shell_of = ""
		for part in [_shell, _frame]:
			if part != null and is_instance_valid(part):
				part.visible = false
		_backing.visible = true
	_blank()
	visible = true
	opened.emit(actor_sno)
	print("shop: actor %d opened in %d ms before the data was read" % [actor_sno, Time.get_ticks_msec() - _waits_from])
	return true


# Nothing of the one shown before stands in the window while the next one's data is read.
func _blank() -> void:
	_make_tab_panel({})
	_clear_rows()
	for holder in [_side, _tabs]:
		if holder != null and is_instance_valid(holder):
			for ch in holder.get_children():
				holder.remove_child(ch)
				ch.queue_free()
	_service_buttons = []
	for label in [_title, _head_text, _banner_text, _subtitle, _note]:
		if label != null and is_instance_valid(label):
			label.text = ""
	_buyback_row.visible = false
	_buyback_box.visible = false
	_detail.visible = false


# A step a frame, none of them waiting for the worker: `busy` is asked, so a long job makes room.
func _read_on() -> void:
	var g = _game()
	if _waits == 2 or g == null or g.busy:
		return
	if _waits == 1:
		if _shell_of != "crafter" and UiStash.own_read():
			_make_shell("crafter")
			_layout()
			return
		vendors.hero_class = _class()
		vendors.hero_level = _level()
		var who := actor
		var v = vendors
		var pics = ui
		var at := _panel_at
		var part: int = Rules.whole("vendors.asked_job_usec", 150000)
		var work := func():
			if not UiStash.read_ahead(v.storage, pics, part):
				return false
			if not at.has("wants"):
				at["wants"] = v.read_crafter(who)
				return false
			return UiStash.read_panels(v.storage, pics, at.wants.dialogs, part, at, at.wants.pictures)
		var done := func(all):
			if bool(all):
				_read_for[who] = true
			if _waits == 2 and is_same(at, _panel_at):
				_waits = 3 if bool(all) else 1
		if g.run(work, done):
			_waits = 2
		return
	if not take_read_ahead(Rules.whole("vendors.adopt_frame_usec", 3000)):
		return
	_waits = 0
	var t0 := Time.get_ticks_msec()
	_fill()
	print("shop: actor %d filled in %d ms, %d ms after it was opened" % [actor, Time.get_ticks_msec() - t0, t0 - _waits_from])
	_say(actor, "greeting")


## Opens for a person standing in the world and closes by itself once the hero stands farther
## from them than the service's reach (vendors.service().reach = flNPCInteractDistance) plus
## LEAVE_SLACK. Ours: the slack (the game's own distance of closing is not in the records).
const Rules = preload("res://viewer/rules.gd")   # rule "vendors.leave_slack" (1.5 m)
var _person: Node3D = null
var _walker: Node3D = null
# The screen reads records as it is filled and used; a job of the worker reads them too, and two
# readers at once can take the game down. So before anything is read here the job in flight is
# let finish (its `done` still comes after; a job is a part of a second).
# The autoload Game, found through the tree (a script run alone, as the checks are, has no such
# name to compile against).
func _game():
	var loop = Engine.get_main_loop()
	return loop.root.get_node_or_null("Game") if loop is SceneTree else null


func _settle() -> void:
	var g = _game()
	if g != null and g.busy:
		g.wait_worker()


func open_for(person: Node3D, walker: Node3D, actor_sno: int, seed := -1) -> bool:
	if not open(actor_sno, seed):
		return false
	_person = person
	_walker = walker
	return true


func _process(_dt: float) -> void:
	_restock_tick()
	if _waits > 0:
		_read_on()
	if not visible or _person == null:
		return
	if not is_instance_valid(_person) or not is_instance_valid(_walker):
		close()
	elif _person.position.distance_to(_walker.position) > float(vendors.service(actor).get("reach", 0.0)) + Rules.num("vendors.leave_slack", 1.5):
		close()


func close() -> void:
	_person = null
	_walker = null
	if not visible:
		return
	visible = false
	var greeted := _waits == 0
	_waits = 0
	_tip.visible = false
	_stash.stop_asking()
	if _tab_toggle != null and is_instance_valid(_tab_toggle):
		_tab_toggle.button_pressed = false
	_stash.close()
	var was := actor
	actor = -1
	if greeted:
		_say(was, "goodbye")
	closed.emit(was)


func _say(who: int, event: String) -> void:
	var c: int = vendors.talk(who, event)
	if c > 0:
		said.emit(c, who)


func _unhandled_input(e: InputEvent) -> void:
	var key := e as InputEventKey
	if listen and visible and key != null and key.pressed and not key.echo and key.keycode == CLOSE_KEY:
		close()
		get_viewport().set_input_as_handled()


# ---- filling ----

func _level() -> int:
	return int(hero.get("level", inventory.level if inventory != null else 1))


func _class() -> int:
	return int(hero.get("class_sno", inventory.class_sno if inventory != null else 0))


func _fill() -> void:
	if actor <= 0:
		return
	var tf := Time.get_ticks_msec()
	var cat0: String = vendors.category(actor)
	vendors.hero_class = _class()                        # the recipes' conditions ask the class
	vendors.hero_level = _level()                        # and the tabs' the level
	if cat0 == "vendor" or cat0 == "crafter":
		_make_shell(cat0)                                # the ground, the plates and the frame of this kind of window
	_title.text = vendors.shown_name(actor)
	if cat0 == "vendor" and _sign != null and is_instance_valid(_sign):
		var logo := int(vendors.vendor(actor).get("logo", 0))
		var own: Texture2D = _stash._img({"hImageFrame": logo}, "hImageFrame") if logo != 0 else null
		_sign.texture = own if own != null else _sign_own
	if _head_text != null:
		_head_text.text = _title.text
	var who: String = vendors.own_name(actor)
	_subtitle.text = who if who != _title.text else ""
	_note.text = ""
	_refresh_money()
	if Time.get_ticks_msec() - tf >= 50:
		print("shop: the person's name and the money written in %d ms" % (Time.get_ticks_msec() - tf))
	for holder in [_side, _tabs]:
		if holder != null:
			for ch in holder.get_children():
				holder.remove_child(ch)
				ch.queue_free()
	var cat: String = vendors.category(actor)
	var shop := cat == "vendor"
	_buyback_title.visible = shop
	if shop:                                             # a craftsman's tab may have dressed it as its foot's heading
		_buyback_title.text = _text_of("Shop_BuybackText")
		_buyback_title.uppercase = false
		_buyback_title.add_theme_font_size_override("font_size", PRICE_SIZE)
		_buyback_title.add_theme_color_override("font_color", TEXT_COLOR)
	_buyback_row.visible = shop
	_detail.visible = not shop
	_buyback_box.visible = (shop and bool(vendors.vendor(actor).get("buyback", false))) or not shop
	_panel.visible = cat != "stash"
	if cat == "stash":
		_stash.open()                                    # the chest has its own window (ui_stash.gd)
		return
	_stash.close()
	if shop:
		_fill_goods()
		_fill_buyback()
	else:
		# a craftsman: the services down the side (the tab's own picture and name), the first open one chosen
		var first := {}
		_service_buttons = []
		var t0 := Time.get_ticks_msec()
		var offered: Array = vendors.services(actor)
		var t1 := Time.get_ticks_msec()
		for s in offered:
			if not bool(s.get("active", true)):
				continue
			var b := Button.new()
			b.disabled = not bool(s.get("unlocked", true))
			_service_buttons.append({"button": b, "service": s})
			var pic: Texture2D = dlg.image(int(s.get("icon", 0))) if int(s.get("icon", 0)) != 0 else null
			# a tab of the row: CrafterTab_Template's box with the tab's picture, its name as the tooltip
			# (the game's tab carries hTooltipText) and on the banner once chosen
			b.custom_minimum_size = _tabs.get_meta("tab_size", Vector2(60, 46)) if _tabs != null else Vector2(0, 52)
			b.tooltip_text = String(s.get("name", ""))
			if pic != null:
				b.icon = pic
				b.expand_icon = true
				b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			else:
				b.text = String(s.get("name", ""))
			var f := dlg.font(FONT)
			if f != null:
				b.add_theme_font_override("font", f)
			b.add_theme_font_size_override("font_size", PRICE_SIZE)
			b.focus_mode = Control.FOCUS_NONE
			if _tabs != null:
				_stash._sounds(b, _stash._s(CRAFT, "CrafterTab_Template"), func(): return is_same(_service, s))
			b.pressed.connect(_pick_service.bind(s))
			(_tabs if _tabs != null else _side).add_child(b)
			if first.is_empty() and not b.disabled:
				first = s
		var t2 := Time.get_ticks_msec()
		_pick_service(first)
		if Time.get_ticks_msec() - t0 >= 50:
			print("shop: a craftsman's screen: the services read in %d ms, the tabs built in %d ms, the first tab filled in %d ms" % [t1 - t0, t2 - t1, Time.get_ticks_msec() - t2])
	_layout()
	_take_drops(_panel)


# A thing dragged from the bag is sold wherever it is let go over the shop: Godot asks only the
# control under the mouse and its parents up to the first that stops the mouse, and the rows and
# boxes do, so each of them passes the drop on to the screen.
func _take_drops(c: Node) -> void:
	for ch in c.get_children():
		if ch is Control:
			if (ch as Control).mouse_filter == Control.MOUSE_FILTER_STOP and not (ch is SellArea):
				(ch as Control).set_drag_forwarding(Callable(), func(_at, data): return can_sell_drop(data), func(_at, data): sell_drop(data))
			_take_drops(ch)


var _reset_texts: Array[String] = []
# The button for new goods at once (StyleWindows RestockCostButton in LeftDetails_ExtraContent, 240 x 100; its text Shop.ManualInventoryReset_Label), at a
# shop whose record has one (VendorDefinition.fSupportsManualRestock). OURS: the price stands in brackets after the words, in place of the coin's picture.
const RESTOCK_STYLE := 787178684                      # StyleButtons, the button's parent style
var _restock_button: Button = null
func _restock_made(where: Rect2) -> void:
	var s: Dictionary = UiStash.named_style(storage, UiStash.BUTTONS, RESTOCK_STYLE)
	var own: Dictionary = _stash._s(WINDOWS, "RestockCostButton")
	var b := Button.new()
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var wide: float = minf(_stash._num(own, "nWidth", 240.0), where.size.x)
	var high: float = minf(_stash._num(own, "nMinHeight", 100.0), where.size.y)
	_put(b, Rect2(Vector2(where.position.x + (where.size.x - wide) * 0.5, where.end.y - high), Vector2(wide, high)))
	var plates := {"normal": "snoBtnTiledStyleNormal", "hover": "snoBtnTiledStyleMouseOver", "pressed": "snoBtnTiledStylePressed", "disabled": "snoBtnTiledStyleDisabled"}
	for state in plates:
		var plate := _tab_plate(int(_stash._num(s, plates[state], 0)))
		if plate != null:
			b.add_theme_stylebox_override(state, plate)
	b.pressed.connect(func():
		if actor > 0 and vendors.restock_now(actor, inventory) == "":
			_restock_tick()
			_refresh_money())
	_shell.add_child(b)
	_restock_button = b


func _restock_shown() -> void:
	if _restock_button == null or not is_instance_valid(_restock_button):
		return
	var v: Dictionary = vendors.vendor(actor)
	_restock_button.visible = bool(v.get("manual_restock", false)) and _opened_seed < 0
	if _restock_button.visible:
		_restock_button.text = "%s (%d)" % [GameText.plain(String(storage.text(SHOP_TEXTS, "ManualInventoryReset_Label"))), int(v.manual_restock_cost)]
		_restock_button.disabled = int(inventory.currencies.get(int(v.manual_restock_currency), 0)) < int(v.manual_restock_cost)


# The restock timer, and new goods when the period turns while the shop stands open.
func _restock_tick() -> void:
	if not visible or actor <= 0 or vendors.category(actor) != "vendor" or _opened_seed >= 0:
		return
	var now: int = vendors.restock_seed(actor)
	if now != restock:
		restock = now
		_fill_goods()
		_take_drops(_panel)
	var left: float = vendors.restock_left(actor)
	if left < 0.0 or not bool(vendors.vendor(actor).get("timer", false)) or _rows.get_child_count() == 0:
		return
	var sec := int(ceil(left))
	var clock := "%d:%02d" % [sec / 60, sec % 60]
	if _reset_texts.is_empty():                          # read once, not beside the worker: this is asked every frame
		var g = _game()
		if g != null and g.busy:
			return
		for label in ["InventoryReset_Label", "InventoryReset_Countdown"]:
			_reset_texts.append(String(storage.text(SHOP_TEXTS, label)))
	var text := "%s %s" % [GameText.plain(_reset_texts[0]), GameText.plain(_reset_texts[1], {"values": {"s1": clock}})]
	if _note.text != text:
		_note.text = text


func _refresh_money() -> void:
	if _gold == null or inventory == null or actor <= 0:
		return
	var cur: int = vendors.currency(actor) if vendors.category(actor) == "vendor" else 0
	_gold.text = _number(int(inventory.currencies.get(cur, 0)))
	if vendors.category(actor) == "vendor":
		_restock_shown()


func _clear_rows() -> void:
	for ch in _rows.get_children():
		_rows.remove_child(ch)
		ch.queue_free()


# The shop's goods: vendors.stock for the hero's level and class. A row: the picture, the name in
# its quality's colour, the price (vendors.price_buy), red when the hero has not enough.
func _fill_goods() -> void:
	_clear_rows()
	var goods: Array = vendors.quest_goods(actor, _level(), inventory) + vendors.stock(actor, _level(), _class(), restock)
	var have := int(inventory.currencies.get(vendors.currency(actor), 0))
	for inst in goods:
		var r := _new_row({"instance": inst})
		r.icon.texture = _icon(inst)
		r.name_label.text = String(inst.get("name", ""))
		r.name_label.add_theme_color_override("font_color", _quality_color(int(inst.get("quality", 0))))
		var price := int(inst.get("price", vendors.price_buy(inst, actor)))
		r.price_label.text = _number(price)
		if price > have:
			r.price_label.add_theme_color_override("font_color", LACK_COLOR)
		_rows.add_child(r)
	if goods.is_empty():
		_note.text = _text_of("CannotPurchase_Text")      # the record's text for a list with nothing to buy
	_layout()                                            # new rows have no size of their own: a purchase, a sale and new goods make them anew


func _fill_buyback() -> void:
	for ch in _buyback_row.get_children():
		_buyback_row.remove_child(ch)
		ch.queue_free()
	var cw := _n("Shop_Item_Window", "nWidth", 90.0)
	var ch_h := _n("buybackBag", "nHeight", 105.0)
	for i in vendors.buyback.size():
		var e: Dictionary = vendors.buyback[i]
		var r := _new_row({"buyback": i, "instance": e.instance})
		r.custom_minimum_size = Vector2(cw, ch_h)
		r.icon.texture = _icon(e.instance)
		r.icon.position = Vector2(4, 2)
		r.icon.size = Vector2(cw - 8, ch_h - 26)
		r.name_label.visible = false
		r.price_label.position = Vector2(0, ch_h - 24)
		r.price_label.size = Vector2(cw - 4, 22)
		r.price_label.text = _number(int(e.price))
		_buyback_row.add_child(r)


# ---- a craftsman ----

# A craftsman's tabs wear the plates of the game's tabs: StyleButtons' style TabSmall (3944, by
# the hash of its name: the tiled styles BtnTab_Unselected, BtnTab_UnselectedOver under the mouse,
# BtnTab_Selected for the chosen one, BtnTab_Disabled for a closed one, and the texts' colours).
# The chosen tab is the one whose service is shown; a press on another one changes it.
const TAB_STYLE := 631077616                  # name hash of "TabSmall"
var _service_buttons: Array = []              # [{button, service}]
var _plates := {}                             # tiled style -> StyleBox (made once: the plate's picture is scaled)
func _tab_plate(tiled: int) -> StyleBox:
	if tiled <= 0:
		return null
	if not _plates.has(tiled):
		var sb: StyleBox = _stash.tiled_box(tiled)           # read ahead with the chest's window when it could be
		if sb != null:
			sb = sb.duplicate()
			# ours: the plate asks for no size of its own; the text keeps a margin inside it
			sb.content_margin_left = 12
			sb.content_margin_right = 12
			sb.content_margin_top = 4
			sb.content_margin_bottom = 4
		_plates[tiled] = sb
	return _plates[tiled]


func _dress_tabs() -> void:
	var st: Dictionary = UiStash.named_style(storage, UiStash.BUTTONS, TAB_STYLE)
	var colors := {"font_color": "rgbaForeground", "font_hover_color": "rgbaForegroundHighlight", "font_disabled_color": "rgbaForegroundDisabled"}
	for e in _service_buttons:
		if not is_instance_valid(e.button):      # (asked before it is given a type: a freed one may not be)
			continue
		var b: Button = e.button
		var chosen: bool = not _service.is_empty() and e.service == _service
		var plates := {
			"normal": "snoBtnTiledStyleSelectedNormal" if chosen else "snoBtnTiledStyleNormal",
			"hover": "snoBtnTiledStyleSelectedMouseOver" if chosen else "snoBtnTiledStyleMouseOver",
			"pressed": "snoBtnTiledStyleSelectedPressed",
			"disabled": "snoBtnTiledStyleDisabled",
		}
		for state in plates:
			var sb := _tab_plate(int(st.get(plates[state], 0)))
			if sb != null:
				b.add_theme_stylebox_override(state, sb)
				if state == "normal":
					b.add_theme_stylebox_override("focus", sb)
				elif state == "pressed":
					b.add_theme_stylebox_override("hover_pressed", sb)
		for key in colors:
			var v = st.get("rgbaForegroundSelectedPushed" if chosen and key != "font_disabled_color" else colors[key])
			if v is Array and (v as Array).size() >= 3:
				b.add_theme_color_override(key, Color(float(v[0]) / 255.0, float(v[1]) / 255.0, float(v[2]) / 255.0))
		b.set_meta("chosen", chosen)


func _pick_service(s: Dictionary) -> void:
	_settle()
	_service = s
	_recipe = {}
	if _banner_text != null:
		_banner_text.text = String(s.get("name", ""))
	_dress_tabs()
	if _box_art != null and _at.has("box_art"):
		_box_art.texture = _at.box_art                   # the shell's own box, unless the tab brings its foot
	_make_tab_panel(s)
	_clear_rows()
	_fill_detail()
	if s.is_empty():
		return
	# The recipes of the service (vendors.recipes), the hidden and the inactive ones left out
	# (RecipeDefinition.bRecipeIsHidden, snoActiveCondition); one above the hero's level is shown
	# dimmed only when CrafterDefinition.bShowLockedRecipes says so (ours: read through the
	# recipe's required_level).
	if String(s.get("kind", "")) == "repair":
		_fill_repair()
		_layout()
		return
	if String(s.get("kind", "")) == "salvage":
		_fill_salvage()
		_layout()
		# HYPOTHESIS (rule "vendors.bag_follows_tab"): the bag turns to the tab of the things
		# this panel takes apart (gear, gems, or where the panel's own things lie)
		if Rules.flag("vendors.bag_follows_tab", true):
			bag_tab_wanted.emit(_salvage_tab())
		return
	if String(s.get("kind", "")) in ["add_socket", "unsocket", "imprint", "enchant"] or _works():
		_work_on = {}
		_imprint_on = {}
		_enchant_on = {}
		_socket_on = {}
		_fill_things()
		_layout()
		# HYPOTHESIS (rule "vendors.bag_follows_tab"): the bag turns to the tab whose things
		# this tab takes - all four take the hero's gear
		if _tab_picks() and Rules.flag("vendors.bag_follows_tab", true):
			bag_tab_wanted.emit(int(inventory.TAB_GEAR))
		return
	var show_locked := false
	var crafter: Dictionary = vendors._record(int(s.get("crafter", -1))) if int(s.get("crafter", -1)) > 0 else {}
	show_locked = int(crafter.get("bShowLockedRecipes", 0)) != 0
	var power: int = items.level_power(_level())
	for rc in vendors.recipes(s):
		if bool(rc.get("hidden", false)) or not bool(rc.get("active", true)):
			continue
		var locked := int(rc.get("required_level", 0)) > _level()
		if locked and not show_locked:
			continue
		var r := _new_row({"recipe": rc})
		var result := int(rc.get("result", -1))
		if result > 0:
			r.icon.texture = _icon({"sno": result})      # the item itself is made when its tooltip is asked for
		r.name_label.text = String(rc.get("name", ""))
		r.name_label.add_theme_color_override("font_color", DIM_COLOR if locked else TEXT_COLOR)
		var cost: int = vendors.recipe_cost(rc, power) + vendors.crafter_tier_cost(rc)   # with the tier's price while it is owed
		r.price_label.text = _number(cost) if cost > 0 else ""
		if cost > int(inventory.gold()):
			r.price_label.add_theme_color_override("font_color", LACK_COLOR)
		_row_needs(r, rc, {}, power)
		_rows.add_child(r)
	if not bool(s.get("doable", false)):
		_note.text = String(s.get("name", ""))
	else:
		_note.text = ""
	_layout()


# The hero's things a service works on: the worn ones, then the bag's gear.
func _things() -> Array:
	var out: Array = []
	for slot in inventory.equipped:
		if inventory.equipped[slot] is Dictionary and not (inventory.equipped[slot] as Dictionary).is_empty():
			out.append(inventory.equipped[slot])
	for inst in inventory.cells(int(inventory.TAB_GEAR)):
		if inst is Dictionary and not (inst as Dictionary).is_empty():
			out.append(inst)
	return out


# The jeweller's and the occultist's tabs (ours as a whole, as the craftsman's screen is):
#   add_socket  a row per thing that may hold one more socket ("sockets n / most"), the recipe's
#               gold as the price; a right click adds it (vendors.add_socket)
#   unsocket    a row per set gem (the thing's name and the gem's); a right click takes it out
#   imprint     a row per thing an aspect fits; a right click shows the aspects that fit it, a
#               right click on one puts it on (vendors.imprint)
#   enchant     a row per thing with a line that may be changed; a right click shows its lines,
#               a right click on one changes it (vendors.enchant)
var _imprint_on := {}
var _enchant_on := {}
# ---- the Codex of Power at the imprint's tab ----
#
# ImprintAspects_Template has no list of aspects: between its two slots stands
# CodexOfPower_Button (370 x 144 on its plate, in Imbue_Methods_Container: its text, a slot
# 70 x 70 with the picture 50 x 50 of the aspect chosen). The window it opens is
# Crafting_All's Overlay_CodexOfPower (Template_COP_Panel): Overlay_BG over the panel,
# COP_Panel_Content with the header (the button's own text), a stack of aspects, the legend
# with CloseBtn. The panel names three stacks (CodexOfPower's old one and CodexOfPower_V2's
# Template_HalfScreen_Content_Stack twice); HYPOTHESIS, behind the rule "vendors.codex_window":
# the occultist's is CodexOfPower_V2's, its rows Template_AspectPowerEntry (100 high: the plate
# BackgroundTexture, Power_Icon_Container 100 x 100 with Power_Icon 66 x 66, the name from
# nLeft 115). The work is paid by MaterialsSection_Template's MaterialCostButton in the foot.
# OURS: every aspect that fits is in the codex (the unlocked ones are the server's). They stand in the window's
# sections by their affix's eCategory (codex_sections.gd): a click on a section's head (Section_Header of
# Template_HalfScreen_CollapsibleContentList) folds it. Over them the field for a text and the keywords (ui_codex_filter.gd). The button is red as it stands: its own style
# names BtnMedium_Selected for the normal state (Medium_Button gives the others).
const COP_V2 := 1805285                       # the UI record CodexOfPower_V2
var _codex_button: Button = null
var _codex_icon: TextureRect = null
var _codex_empty: Texture2D = null
var _codex_uid := -1
var _codex_affix := 0                         # the aspect chosen for the thing in the slot
var _codex_veil: Control = null
var _codex_entries: Array = []                # the open window's rows (Buttons)
const CodexFilter = preload("res://viewer/ui_codex_filter.gd")
var _codex_filter: CodexFilter = null
var _pay_button: Button = null
var _pay_line: Label = null

func _codex_on() -> bool:
	return _codex_button != null and is_instance_valid(_codex_button)


func _codex_free() -> void:
	_codex_close()
	_codex_button = null
	_codex_icon = null
	_affix_button = null
	_codex_affix = 0
	for c in [_pay_button, _pay_line]:
		if c != null and is_instance_valid(c):
			c.get_parent().remove_child(c)
			c.queue_free()
	_pay_button = null
	_pay_line = null


func _make_codex_button(uid: int, aw: float, ah: float) -> void:
	var S = _stash
	_codex_uid = uid
	var hold: Dictionary = S._s(uid, "Imbue_Methods_Container")
	var f: Dictionary = S._s(uid, "CodexOfPower_Button")
	var hh: float = S._num(hold, "nHeight", 240.0)
	var htop: float = (ah - hh) * 0.5 + S._num(hold, "nTop", 0.0)      # anchored to the middle
	var sz := Vector2(S._num(f, "nWidth", 370.0), S._num(f, "nHeight", 144.0))
	var b: Button = S._text_button(f, "")
	b.position = Vector2((aw - sz.x) * 0.5, htop + (hh - sz.y) * 0.5 + S._num(f, "nTop", 0.0))
	b.size = sz
	var tf: Dictionary = S._s(uid, "CodexOfPower_BtnText")
	var tl: Label = _slot_label(tf)
	tl.uppercase = S._num(tf, "bTextAllCaps", 0) != 0
	tl.position = Vector2(S._num(tf, "nLeft", 10.0), S._num(tf, "nTop", 20.0))
	tl.size = Vector2(sz.x - S._num(tf, "nLeft", 10.0) - S._num(tf, "nRight", 10.0), S._num(tf, "nHeight", 65.0))
	b.add_child(tl)
	var bg: Dictionary = S._s(uid, "CodexOfPower_Slot_BG")
	var bsz := Vector2(S._num(bg, "nWidth", 70.0), S._num(bg, "nHeight", 70.0))
	S._picture(b, S._img(bg, "hImageFrame"), Rect2(Vector2((sz.x - bsz.x) * 0.5, sz.y - S._num(bg, "nBottom", 20.0) - bsz.y), bsz))
	var sf: Dictionary = S._s(uid, "CodexOfPower_Slot")
	var isz := Vector2(S._num(sf, "nWidth", 50.0), S._num(sf, "nHeight", 50.0))
	_codex_empty = S._img(sf, "hImageFrame")
	_codex_icon = S._picture(b, _codex_empty, Rect2(Vector2((sz.x - isz.x) * 0.5, sz.y - S._num(sf, "nBottom", 29.0) - isz.y), isz))
	b.pressed.connect(_codex_open)
	b.gui_input.connect(func(e: InputEvent):
		var mb := e as InputEventMouseButton
		if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			_codex_pick(0))                                # HYPOTHESIS: the right click clears the aspect (Hotkey_ClearAspect)
	_tab_panel.add_child(b)
	_codex_button = b
	_make_pay(_codex_pay)


# The foot's button (MaterialsSection_Template's MaterialCostButton) and the line of what the
# work asks; `on_press` does the work.
func _make_pay(on_press: Callable) -> void:
	var S = _stash
	var ms: Dictionary = S._s(CRAFT, "MaterialCostButton")
	_pay_button = S._text_button(ms, "")
	_pay_button.size = Vector2(maxf(S._num(ms, "nMinWidth", 345.0), S._num(ms, "nWidth", 300.0)), S._num(ms, "nMinHeight", 100.0))
	_pay_button.clip_text = true
	_pay_button.pressed.connect(on_press)
	_buyback_box.add_child(_pay_button)
	_pay_line = _label(PRICE_SIZE, TEXT_COLOR)
	_pay_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pay_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pay_line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_buyback_box.add_child(_pay_line)


# The foot's parts in its box: MaterialsContentStack keeps nRight 25 from the edge, its parts
# 13 apart; the button in the middle of the height.
func _place_pay(box: Rect2) -> void:
	if _pay_button == null or not is_instance_valid(_pay_button):
		return
	var st: Dictionary = _stash._s(CRAFT, "MaterialsContentStack")
	var right: float = _stash._num(st, "nRight", 25.0)
	var gap: float = _stash._num(st, "nStackSpacing", 13.0)
	_pay_button.position = Vector2(box.size.x - right - _pay_button.size.x, (box.size.y - _pay_button.size.y) * 0.5)
	_pay_line.position = Vector2(gap, 0)
	_pay_line.size = Vector2(maxf(0.0, _pay_button.position.x - 2.0 * gap), box.size.y)


func _codex_refresh() -> void:
	if not _codex_on():
		return
	var on: Dictionary = _imprint_on
	_codex_button.disabled = on.is_empty()
	var picture: Texture2D = _codex_empty
	for a in (vendors.imprint_choices(on) if _codex_affix > 0 else []):
		if int(a.affix) == _codex_affix and int(a.get("icon", 0)) != 0:
			picture = dlg.image(int(a.icon))
	_codex_icon.texture = picture
	if _pay_button == null or not is_instance_valid(_pay_button):
		return
	# "Essence_Purchase_Imbue" (Kup naznaczenie), "ImprintAspectCost": HYPOTHESIS, by the labels' names
	_pay_write(vendors.imprint_recipe(_service), on, _codex_affix > 0, "ImprintAspectCost", "Essence_Purchase_Imbue")


# Writes the foot: the button `buy_label` with the gold, the line `cost_label` with the
# materials (have / asked); the button is off when there is no thing, `ready` is false or the
# hero cannot pay (then the line is red).
func _pay_write(recipe: Dictionary, on: Dictionary, ready: bool, cost_label: String, buy_label: String) -> void:
	if _pay_button == null or not is_instance_valid(_pay_button):
		return
	var power := int(on.get("power", 0))
	var why: String = "none" if on.is_empty() or not ready else String(vendors._affords(recipe, inventory, power, on))
	_pay_button.disabled = why != ""
	var parts: PackedStringArray = []
	if not on.is_empty():
		for n in vendors.needs(recipe, inventory, power, on):
			var own := String(storage.text(270735, "NumberOfMaterials")).replace("{s1}", _number(int(n.have))).replace("{s2}", _number(int(n.need))).replace("\r", "").replace("\n", "")
			parts.append("%s %s" % [String(n.name), GameText.plain(own)])
	var cost: int = vendors.recipe_cost(recipe, power) if not recipe.is_empty() and not on.is_empty() else 0
	# both texts keep a place "{s1}" for a number: the gold on the button, the materials in the line
	if cost > 0 and not String(storage.text(270735, buy_label)).contains("{s1}"):
		parts.append(_number(cost))                      # ours: the gold in the line when the button's text keeps no place for it
	var head := String(storage.text(270735, cost_label))
	var asked := ", ".join(parts)
	_pay_line.text = "" if on.is_empty() else GameText.plain(head.replace("{s1}", asked) if head.contains("{s1}") else "%s\n%s" % [head, asked])
	var buy := String(storage.text(270735, buy_label))
	_pay_button.text = GameText.plain(buy.replace("{s1}", _number(cost) if cost > 0 else "")).strip_edges()
	_pay_line.add_theme_color_override("font_color", LACK_COLOR if why in ["money", "materials"] else TEXT_COLOR)


# The thing as the work will leave it: a copy with the aspect put on by the seed the payment
# will use, so the second slot's tooltip shows the very lines the thing gets. {} with no thing
# or no aspect chosen.
func _codex_preview() -> Dictionary:
	if _imprint_on.is_empty() or _codex_affix <= 0:
		return {}
	var copy: Dictionary = _imprint_on.duplicate(true)
	return copy if items.imprint(copy, _codex_affix, hash([actor, _crafts + 1])) else {}


# ---- the lines a thing may get at the enchanting ----
#
# EnchantItems_Template: ViewPossibleAffixes_Button (65 x 65 in ViewPossibleAffixesContainer,
# nTop 10 and nRight 10 from the tab's corner; its pictures hImageFrameIcon...; its tooltip the
# Crafting text "ViewPossibleAffixes"). The records hold no window for the list, so it is
# OURS: the codex's overlay and plate, the header "PossibleAffixes" of the Crafting list, one
# line for each affix with its range (items.enchant_choices, of every line that may be
# changed, each affix once), the legend's close button. Under the rule "vendors.affix_list".
var _affix_button: Button = null
var _affix_lines := 0                         # the open list's lines (for the checks)

func _make_affix_button(uid: int, aw: float) -> void:
	var S = _stash
	var hold: Dictionary = S._s(uid, "ViewPossibleAffixesContainer")
	var f: Dictionary = S._s(uid, "ViewPossibleAffixes_Button")
	var sz := Vector2(S._num(f, "nWidth", 65.0), S._num(f, "nHeight", 65.0))
	var b: Button = S._text_button(f, "")
	b.position = Vector2(aw - S._num(hold, "nRight", 10.0) - sz.x, S._num(hold, "nTop", 10.0))
	b.size = sz
	var pic: TextureRect = S._picture(b, S._img(f, "hImageFrameIcon"), Rect2(Vector2.ZERO, sz))
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	b.tooltip_text = GameText.plain(String(storage.text(270735, "ViewPossibleAffixes")))
	b.pressed.connect(_affix_open)
	_tab_panel.add_child(b)
	_affix_button = b


# Every affix some changeable line of the thing may become, each once, in the pool's order.
func _affix_pool(inst: Dictionary) -> Array:
	var out: Array = []
	var seen := {}
	for c in vendors.enchant_choices(inst):
		for a in items.enchant_choices(inst, int(c.index)):
			if not seen.has(int(a.sno)):
				seen[int(a.sno)] = true
				out.append(a)
	return out


func _affix_open() -> void:
	_codex_close()
	if _enchant_on.is_empty():
		return
	var S = _stash
	var veil := Control.new()
	veil.name = "Affixes"
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	veil.size = _panel.size
	_panel.add_child(veil)
	_codex_veil = veil                               # one overlay at a time, closed as the codex is
	veil.gui_input.connect(func(e: InputEvent):
		var mb := e as InputEventMouseButton
		if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_codex_close())
	var ob: Dictionary = S._s(CRAFT, "Overlay_BG")
	var dim: Control = S._box(veil, Rect2(0, S._num(ob, "nTop", 65.0), veil.size.x, maxf(0.0, veil.size.y - S._num(ob, "nTop", 65.0) - S._num(ob, "nBottom", 80.0))))
	dim.clip_contents = true
	S._plate(dim, int(S._num(ob, "snoTiledStyle", 587380)))
	var cs: Dictionary = S._s(CRAFT, "COP_V2_ContentStack")
	var side: float = S._num(cs, "nLeft", 15.0)
	var over: float = S._num(cs, "nTop", 80.0)
	var under: float = S._num(cs, "nBottom", 80.0)
	# the frame of the codex's content (COP_Panel_Content: 660 x 980 in the panel's middle, on its plate)
	var pc: Dictionary = S._s(CRAFT, "COP_Panel_Content")
	var w: float = minf(veil.size.x, S._num(pc, "nWidth", 660.0))
	var h: float = minf(veil.size.y, S._num(pc, "nHeight", 980.0))
	var box: Control = S._box(veil, Rect2((veil.size.x - w) * 0.5, (veil.size.y - h) * 0.5 + S._num(pc, "nTop", 0.0), w, h))
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	var ground: Control = S._box(box, Rect2(Vector2.ZERO, Vector2(w, h)))
	ground.clip_contents = true
	S._plate(ground, int(S._num(pc, "snoTiledStyle", 787949)))
	var head := _label(NAME_SIZE, TEXT_COLOR)
	head.text = GameText.plain(String(storage.text(270735, "PossibleAffixes")))
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.position = Vector2(side, 0)
	head.size = Vector2(w - 2.0 * side, over)
	box.add_child(head)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.position = Vector2(side, over)
	sc.size = Vector2(w - 2.0 * side, maxf(0.0, h - over - under))
	box.add_child(sc)
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.add_theme_constant_override("separation", 6)
	sc.add_child(stack)
	var bar_w: float = _dress_scroll(sc, S._s(COP_V2, "Powers_ScrollBox"))    # ours: the bar of the codex's list
	var f := dlg.font(FONT)
	var colors: Dictionary = GameText.font_colors(storage)
	_affix_lines = 0
	for a in _affix_pool(_enchant_on):
		var rt := RichTextLabel.new()
		rt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rt.fit_content = true
		rt.scroll_active = false
		rt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rt.custom_minimum_size = Vector2(sc.size.x - maxf(16.0, bar_w), 0)
		for key in ["normal_font", "bold_font", "italics_font", "bold_italics_font"]:
			if f != null:
				rt.add_theme_font_override(key, f)
			rt.add_theme_font_size_override(key + "_size", PRICE_SIZE)
		rt.add_theme_color_override("default_color", TEXT_COLOR)
		GameText.fill(rt, String(a.get("markup", a.get("text", ""))), {
			"colors": colors,
			"icon": func(n: String): return dlg.image(GameText.token_hash(n, false)),
			"icon_height": float(PRICE_SIZE),
		})
		stack.add_child(rt)
		_affix_lines += 1
	var cf: Dictionary = S._s(CRAFT, "CloseBtn")
	var cb: Button = S._text_button(cf, S._text_by_hash(cf.get("hText")))
	cb.size = Vector2(S._num(cf, "nWidth", 200.0), minf(under - 16.0, maxf(S._num(cf, "nHeight", 0.0), S._num(cf, "nMinHeight", 48.0))))
	cb.position = Vector2((w - cb.size.x) * 0.5, h - under + (under - cb.size.y) * 0.5)
	cb.clip_text = true
	cb.pressed.connect(_codex_close)
	box.add_child(cb)


# ---- the lines of the enchanting as the game's entries ----
#
# Enchant_Item_Container's Affix_List holds Affix_Entry_1..4, each Crafting_All's Affix_Entry:
# a row 130 high (margins 10 / 5, its parts 10 apart) of Affix_Radio (60 x 60, a radio button)
# and Affix_Name (280 wide, the line's text). One is chosen; the foot's button pays, as at the
# other slot tabs. HYPOTHESIS by the labels' names: the Crafting texts
# "Essence_Purchase_AffixRerolling" on the button and "EnchantCost" in the line. OURS: an
# entry is as high as the list's room lets when four of 130 do not fit. Under the rule
# "vendors.enchant_entries"; off: a row per line, paid by a click.
var _enchant_line := -1                       # the chosen line: a place in the thing's affixes
var _enchant_radios: Array = []               # [{index, button}]

func _enchant_entries_on() -> bool:
	return _tab_slot_icon != null and is_instance_valid(_tab_slot_icon) and Rules.flag("vendors.enchant_entries", true) and not (_stash._s(CRAFT, "Affix_Entry") as Dictionary).is_empty()


func _fill_enchant_entries() -> void:
	var S = _stash
	_enchant_radios = []
	var choices: Array = vendors.enchant_choices(_enchant_on)
	var found := false
	for c in choices:
		found = found or int(c.index) == _enchant_line
	if not found:
		_enchant_line = int(choices[0].index) if choices.size() == 1 else -1
	var ef: Dictionary = S._s(CRAFT, "Affix_Entry")
	var rf: Dictionary = S._s(CRAFT, "Affix_Radio")
	var nf: Dictionary = S._s(CRAFT, "Affix_Name")
	var room: float = float((_tab_at.get("list", Rect2()) as Rect2).size.y)
	var sep := float(_rows.get_theme_constant("separation"))
	var eh: float = S._num(ef, "nHeight", 130.0)
	var rsz := Vector2(S._num(rf, "nWidth", 60.0), S._num(rf, "nHeight", 60.0))
	if room > 0.0 and not choices.is_empty():
		eh = clampf(floor(room / choices.size()) - sep, rsz.y + 2.0 * S._num(ef, "flTop", 5.0), eh)
	var left: float = S._num(ef, "flLeft", 10.0)
	var gap: float = S._num(ef, "nStackSpacing", 10.0)
	var nw: float = S._num(nf, "nWidth", S._num(nf, "nMinWidth", 280.0))
	for c in choices:
		var e := Control.new()
		e.custom_minimum_size = Vector2(left + rsz.x + gap + nw + S._num(ef, "flRight", 10.0), eh)
		e.size_flags_horizontal = Control.SIZE_SHRINK_CENTER      # eHorizontalAnchoring 1
		var rb := Button.new()
		rb.focus_mode = Control.FOCUS_NONE
		rb.toggle_mode = true
		rb.position = Vector2(left, (eh - rsz.y) * 0.5)
		rb.size = rsz
		S._sounds(rb, rf, func(): return _enchant_line == int(c.index))
		S._dress(rb, rf, [], ["hImageFrame", "hImageFrameMouseOver", "hRadioButtonImageFrame"])
		rb.button_pressed = int(c.index) == _enchant_line
		rb.pressed.connect(_enchant_pick.bind(int(c.index)))
		e.add_child(rb)
		var nl: Label = S._label(int(S._num(nf, "snoFont", FONT)), int(S._num(nf, "dwFontSize", 18)), S._color(nf, "rgbaForeground", TEXT_COLOR))
		nl.text = String(c.text)
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		nl.mouse_filter = Control.MOUSE_FILTER_STOP              # a click on the text picks the line too
		nl.gui_input.connect(func(ev: InputEvent):
			var mb := ev as InputEventMouseButton
			if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				_enchant_pick(int(c.index)))
		nl.position = Vector2(left + rsz.x + gap, 0)
		nl.size = Vector2(nw, eh)
		e.add_child(nl)
		_rows.add_child(e)
		_enchant_radios.append({"index": int(c.index), "button": rb})
	_pay_write(vendors.enchant_recipe(_service, _enchant_on), _enchant_on, _enchant_line >= 0, "EnchantCost", "Essence_Purchase_AffixRerolling")


func _enchant_pick(index: int) -> void:
	_enchant_line = index
	for r in _enchant_radios:
		if is_instance_valid(r.button):
			(r.button as Button).set_pressed_no_signal(int(r.index) == index)
	_pay_write(vendors.enchant_recipe(_service, _enchant_on), _enchant_on, _enchant_line >= 0, "EnchantCost", "Essence_Purchase_AffixRerolling")


func _enchant_pay() -> void:
	if _enchant_on.is_empty() or _enchant_line < 0:
		return
	_crafts += 1
	if vendors.enchant(_service, inventory, _enchant_on, _enchant_line, hash([actor, _crafts])) == "":
		_say(actor, "crafted")
		did.emit("enchant", _enchant_on)
		_refresh_money()
	_fill_things()
	_layout()


# ---- a socket added at the jeweller's slot tab ----
#
# AddSocket_Template is a slot tab as the occultist's: AddSocket_Item_BG takes the thing,
# AddSocket_Item-Modified_BG shows it as it will be, the foot's button pays. HYPOTHESIS by the
# labels' names: the Crafting texts "Jeweler_Purchase_AddSocket" (Kup gniazdo) on the button
# and "AddSocketCost" in the line. Under the rule "vendors.socket_slot"; off: a row per thing.
var _socket_on: Dictionary = {}

func _socket_preview() -> Dictionary:
	if _socket_on.is_empty():
		return {}
	var copy: Dictionary = _socket_on.duplicate(true)
	return copy if items.add_socket(copy) else {}


func _socket_pay() -> void:
	if _socket_on.is_empty():
		return
	if vendors.add_socket(_service, inventory, _socket_on) == "":
		_say(actor, "crafted")
		did.emit("socket", _socket_on)
		_refresh_money()
		if int(_socket_on.get("sockets", 0)) >= int(items.max_sockets(_socket_on)):
			_socket_on = {}                              # no more fits: the slot is free again
	_fill_things()
	_layout()


# The slot of an enchant / imprint tab is emptied: no thing, no aspect chosen, no rows.
func _slot_empty() -> void:
	if _enchant_on.is_empty() and _imprint_on.is_empty() and _socket_on.is_empty():
		return
	_socket_on = {}
	_enchant_on = {}
	_enchant_line = -1
	_imprint_on = {}
	_codex_affix = 0
	_codex_close()
	_tip.visible = false
	_fill_things()
	_layout()


# A slot's picture shows its thing's tooltip under the pointer.
func _slot_tips(pic: TextureRect, what: Callable) -> void:
	pic.mouse_filter = Control.MOUSE_FILTER_PASS
	pic.mouse_entered.connect(func(): _show_tip(pic, what.call()))
	pic.mouse_exited.connect(func(): _tip.visible = false)


# A list's scroll bar as the records give it: the dialog Controls' named style "Scrollbar"
# (what the game's Scrollbar controls stand on: nWidth 24, the plate ScrollSmallFraming) and
# the scroll box's own flScrollbarWidth. The handle's pictures are GlobalUIData's (the rule
# "vendors.scroll_handle_by_record"); without them, or with the rule off, it is OURS, a
# plain block of the rule's colour ("vendors.scroll_handle_color"), inside the track's frame:
# by the plate's side cuts where it has both, else (ScrollSmallFraming is cut at its ends only)
# by the rule "vendors.scroll_handle_inset". Under the rule
# "vendors.scroll_bar_by_record"; returns the bar's width (0 when left as the engine's).
# Its sounds (snoScrollbarMouseOverSound, snoScrollbarClickSound of the same style) are tied once a
# list by ui_sound.gd, under the rule "vendors.scroll_bar_sounds" (asked when the list is made).
func _dress_scroll(sc: ScrollContainer, box_style: Dictionary) -> float:
	if not sc.has_meta("bar_sounds") and Rules.flag("vendors.scroll_bar_sounds", true):
		sc.set_meta("bar_sounds", true)
		UiSound.wire(storage, UiStash.CONTROLS, "Scrollbar", sc)
	if _stash == null or not Rules.flag("vendors.scroll_bar_by_record", true):
		return 0.0
	var S = _stash
	var st: Dictionary = UiStash.named_style(storage, UiStash.CONTROLS, UiDialog.name_hash("Scrollbar"))
	var w: float = S._num(box_style, "flScrollbarWidth", S._num(st, "nWidth", 24.0))
	var bar := sc.get_v_scroll_bar()
	if bar == null or w <= 0.0:
		return 0.0
	bar.custom_minimum_size.x = w
	var track: StyleBox = S.tiled_box(int(S._num(st, "snoTiledStyle", 0)))
	var inset := maxf(0.0, Rules.num("vendors.scroll_handle_inset", 5.0))
	if track is StyleBoxTexture:
		var cut_l: float = (track as StyleBoxTexture).texture_margin_left
		var cut_r: float = (track as StyleBoxTexture).texture_margin_right
		if minf(cut_l, cut_r) > 0.0 and cut_l + cut_r <= w * 0.5:
			inset = maxf(cut_l, cut_r)
	inset = minf(inset, floorf(w * 0.4))
	if track != null:
		# the container keeps the rows off the bar by the plate's own least width, not by
		# custom_minimum_size: the plate (a copy, the kept one serves others) is given the width
		track = track.duplicate()
		track.content_margin_left = w * 0.5
		track.content_margin_right = w * 0.5
		for k in ["scroll", "scroll_focus"]:
			bar.add_theme_stylebox_override(k, track)
	var handle := StyleBoxFlat.new()
	handle.bg_color = Color.from_string(Rules.text("vendors.scroll_handle_color", "5a5248"), DIM_COLOR)
	handle.border_color = Color(0, 0, 0, 0)              # a clear border: the track's frame is seen through it
	handle.border_width_left = int(inset)
	handle.border_width_right = int(inset)
	handle.set_content_margin_all(0)
	for k in ["grabber", "grabber_highlight", "grabber_pressed"]:
		bar.add_theme_stylebox_override(k, handle)
	# the game's own pictures of it (GlobalUIData.tScrollbarStyles), as wide as the bar: they have clear sides
	var own: Array = dlg.scroll_handles() if dlg != null and Rules.flag("vendors.scroll_handle_by_record", true) else []
	for i in mini(own.size(), 3):
		bar.add_theme_stylebox_override(["grabber", "grabber_highlight", "grabber_pressed"][i], own[i])
	return maxf(w, bar.get_combined_minimum_size().x)    # the plate's own margins may ask for more


# The wheel over a list: to the next row's top (down) or the one before (up).
func _row_wheel(ev: InputEvent, sc: ScrollContainer, stack: Control) -> void:
	var mb := ev as InputEventMouseButton
	if mb == null or not mb.pressed or not (mb.button_index in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP]):
		return
	var at := float(sc.scroll_vertical)
	var to := at
	if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		to = -1.0
		for ch in stack.get_children():
			if to < 0.0 and (ch as Control).visible and (ch as Control).position.y > at + 0.5:
				to = (ch as Control).position.y
		if to < 0.0:
			to = at
	else:
		to = 0.0
		for ch in stack.get_children():
			if (ch as Control).visible and (ch as Control).position.y < at - 0.5:
				to = (ch as Control).position.y
	sc.scroll_vertical = int(round(to))
	sc.accept_event()


func _control_in(at: Dictionary, n: String) -> Dictionary:
	for c in at.get("arChildren", []):
		if String(c.get("szName", "")) == n:
			return c
		var got := _control_in(c, n)
		if not got.is_empty():
			return got
	return {}


# A section's head: its name and how many it has on the plate of Section_Header_Container, and what they may be put on. A click folds
# its rows away.
func _codex_head(one: Dictionary, rows: Array, w: float) -> Button:
	var S = _stash
	# (the dialog has an older list's controls of the same names before these: looked for in this template only)
	var at_all: Dictionary = S.raw_control(storage, COP_V2, "Template_HalfScreen_CollapsibleContentList")
	var style := func(n: String) -> Dictionary: return S.fields_of(storage, COP_V2, _control_in(at_all, n))
	var f: Dictionary = style.call("Section_Header")
	var tall: float = S._num(f, "nHeight", 48.0)
	var b := Button.new()
	b.name = "Section_%d" % int(one.category)
	b.focus_mode = Control.FOCUS_NONE
	b.toggle_mode = true
	b.button_pressed = true
	b.custom_minimum_size = Vector2(0, tall + S._num(f, "nBottom", 4.0))
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var plate: StyleBox = S.tiled_box(int(S._num(style.call("Section_Header_Container"), "snoTiledStyle", 1481782)))
	for st in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		b.add_theme_stylebox_override(st, plate if plate != null else StyleBoxEmpty.new())
	var inside: Dictionary = style.call("LeftAlignedText")
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", int(S._num(style.call("TabTileStack"), "nStackSpacing", 6.0)))
	line.position = Vector2(S._num(f, "nLeft", 10.0) + S._num(inside, "nLeft", 50.0), 0)
	line.size.y = tall
	b.add_child(line)
	for t in [["Tab_Name_Text", String(one.title).to_upper()], ["Progress_Text", GameText.plain(String(storage.text(CodexSections.LIST, "HalfScreenProgressText")), {"values": {"s1": str(one.aspects.size())}})]]:
		var tf: Dictionary = style.call(t[0])
		var l: Label = S._label(int(S._num(tf, "snoFont", FONT)), int(S._num(tf, "dwFontSize", 18)), S._color(tf, "rgbaForeground", TEXT_COLOR))
		l.name = t[0]
		l.text = t[1]
		line.add_child(l)
	var at: float = w - S._num(f, "nRight", 10.0) - S._num(inside, "nRight", 6.0)
	var gap: float = S._num(style.call("EquipmentTypeStack"), "nStackSpacing", 1.0)
	for i in range(one.pictures.size() - 1, -1, -1):
		var pf: Dictionary = style.call(one.pictures[i])
		var side := Vector2(S._num(pf, "nWidth", 32.0), S._num(pf, "nHeight", 32.0))
		at -= side.x
		S._picture(b, S._img(pf, "hImageFrame"), Rect2(Vector2(at, (tall - side.y) * 0.5), side)).name = one.pictures[i]
		at -= gap
	b.toggled.connect(func(_on): _codex_sift())
	b.set_meta("rows", rows)
	return b


# Which rows are seen: those of the open sections that the filters let through; a section none of whose are goes too.
func _codex_sift() -> void:
	if _codex_veil == null or not is_instance_valid(_codex_veil):
		return
	var through := func(r) -> bool: return _codex_filter == null or _codex_filter.passes(r.get_meta("says", ""), r.get_meta("tags", []))
	var headed := {}
	for b in _codex_veil.find_children("Section_*", "Button", true, false):
		var left := 0
		for r in b.get_meta("rows", []):
			var on: bool = through.call(r)
			left += int(on)
			r.visible = on and b.button_pressed
			headed[r] = true
		b.visible = left > 0
		b.find_child("Progress_Text", true, false).text = GameText.plain(String(storage.text(CodexSections.LIST, "HalfScreenProgressText")), {"values": {"s1": str(left)}})
	for r in _codex_entries:
		if not headed.has(r):
			r.visible = through.call(r)


func _codex_close() -> void:
	if _codex_veil != null and is_instance_valid(_codex_veil):
		_codex_veil.get_parent().remove_child(_codex_veil)
		_codex_veil.queue_free()
	_codex_veil = null
	_codex_filter = null
	_codex_entries = []


func _codex_pick(affix: int) -> void:
	_codex_affix = affix
	_codex_close()
	_codex_refresh()


func _codex_pay() -> void:
	if _imprint_on.is_empty() or _codex_affix <= 0:
		return
	_crafts += 1
	if vendors.imprint(_service, inventory, _imprint_on, _codex_affix, hash([actor, _crafts])) == "":
		_say(actor, "crafted")
		did.emit("imprint", _imprint_on)
		_codex_affix = 0
		_refresh_money()
	_fill_things()
	_layout()


func _codex_open() -> void:
	_codex_close()
	if _imprint_on.is_empty() or not _codex_on():
		return
	var S = _stash
	var veil := Control.new()
	veil.name = "Codex"
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	veil.size = _panel.size
	_panel.add_child(veil)
	_codex_veil = veil
	veil.gui_input.connect(func(e: InputEvent):
		var mb := e as InputEventMouseButton
		if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_codex_close())
	var ob: Dictionary = S._s(CRAFT, "Overlay_BG")
	var dim: Control = S._box(veil, Rect2(0, S._num(ob, "nTop", 65.0), veil.size.x, maxf(0.0, veil.size.y - S._num(ob, "nTop", 65.0) - S._num(ob, "nBottom", 80.0))))
	dim.clip_contents = true
	S._plate(dim, int(S._num(ob, "snoTiledStyle", 587380)))
	# the content: COP_Panel_Content by its style (StyleWindows' PanelStyle_Container_Overlay:
	# 660 x 980 in the panel's middle, on its plate); the stack keeps 15 at each side, 80 over
	# and under (COP_V2_ContentStack)
	var cs: Dictionary = S._s(CRAFT, "COP_V2_ContentStack")
	var side: float = S._num(cs, "nLeft", 15.0)
	var over: float = S._num(cs, "nTop", 80.0)
	var under: float = S._num(cs, "nBottom", 80.0)
	var pc: Dictionary = S._s(CRAFT, "COP_Panel_Content")
	var w: float = minf(veil.size.x, S._num(pc, "nWidth", 660.0))
	var h: float = minf(veil.size.y, S._num(pc, "nHeight", 980.0))
	var box: Control = S._box(veil, Rect2((veil.size.x - w) * 0.5, (veil.size.y - h) * 0.5 + S._num(pc, "nTop", 0.0), w, h))
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	var ground: Control = S._box(box, Rect2(Vector2.ZERO, Vector2(w, h)))
	ground.clip_contents = true
	S._plate(ground, int(S._num(pc, "snoTiledStyle", 787949)))
	var tf: Dictionary = S._s(_codex_uid, "CodexOfPower_BtnText")
	var head: Label = _slot_label(tf)
	head.uppercase = S._num(tf, "bTextAllCaps", 0) != 0
	head.position = Vector2(side, 0)
	head.size = Vector2(w - 2.0 * side, over)
	box.add_child(head)
	var choices: Array = vendors.imprint_choices(_imprint_on)
	if Rules.flag("vendors.codex_my_class", true):
		# (the whole codex has the button "my class only"; this window has none: HYPOTHESIS, it lists the hero's class alone)
		var place := int(items.class_index(inventory.class_sno))
		choices = choices.filter(func(a): return CodexFilter.of_class(items._aspect_affixes.get(int(a.affix), {}), place))
	if Rules.flag("vendors.codex_filters", true) and not choices.is_empty():
		_codex_filter = CodexFilter.new()
		var there := []
		for a in choices:
			for t in CodexFilter.of(storage, items._aspect_affixes.get(int(a.affix), {})):
				if not there.has(t):
					there.append(t)
		var strip: Control = _codex_filter.make(S, storage, w - 2.0 * side, there, h - over - under - 68.0)
		strip.position = Vector2(side, over)
		over += strip.size.y + S._num(S._s(COP_V2, "ContentStack"), "nStackSpacing", 6.0)
		strip.z_index = 1
		box.add_child(strip)
		_codex_filter.changed.connect(_codex_sift)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.position = Vector2(side, over)
	sc.size = Vector2(w - 2.0 * side, maxf(0.0, h - over - under))
	box.add_child(sc)
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.add_theme_constant_override("separation", int(S._num(S._s(COP_V2, "ContentStack"), "nStackSpacing", 6.0)))
	sc.add_child(stack)
	# OURS (rule "vendors.codex_scroll_by_row"): the wheel moves the list by a whole row, so
	# a row always starts at the list's top (the records' scroll boxes name only the bar's
	# width and when it shows, no step); the bar dragged by hand moves freely
	if Rules.flag("vendors.codex_scroll_by_row", true):
		sc.gui_input.connect(_row_wheel.bind(sc, stack))
	var bar_w: float = _dress_scroll(sc, S._s(COP_V2, "Powers_ScrollBox"))
	var ef: Dictionary = S._s(COP_V2, "Template_AspectPowerEntry")
	var eh: float = S._num(ef, "nHeight", 100.0)
	# ours: the list ends on a whole row (when the rows are all of one height)
	var step: float = eh + float(stack.get_theme_constant("separation"))
	if step > 0.0 and sc.size.y >= eh and not (Rules.flag("vendors.codex_values", true) and items.has_method("aspect_ranks")):
		sc.size.y = floor((sc.size.y + float(stack.get_theme_constant("separation"))) / step) * step - float(stack.get_theme_constant("separation"))
	var plate: StyleBox = S.tiled_box(int(S._num(S._s(COP_V2, "BackgroundTexture"), "snoTiledStyle", 593646)))
	var ic: Dictionary = S._s(COP_V2, "Power_Icon_Container")
	var icon_box := Vector2(S._num(ic, "nWidth", 100.0), S._num(ic, "nHeight", 100.0))
	var pi: Dictionary = S._s(COP_V2, "Power_Icon")
	var isz := Vector2(S._num(pi, "nWidth", 66.0), S._num(pi, "nHeight", 66.0))
	var nf: Dictionary = S._s(COP_V2, "AspectName_Text")
	var ns: Dictionary = S._s(COP_V2, "Name_Identifer_Stack")
	# The row's second line (AspectMajorValue_Text, under the name in NameValue_Container_Stack,
	# 2 apart, wrapped) and the rank on the picture (RankNumber_Text, bottom right on its own
	# picture): items.aspect_ranks gives the line with its range from rank 1 to the highest
	# and that highest rank. OURS: the rank the codex holds is the server's - the highest
	# (rule "vendors.codex_rank_max") or the first; the row grows with its text (the
	# template's bEncloseChildren), so with the second line the list no longer ends on a
	# whole row; the rank as "n/n" when the record's text gives nothing. Under the rule
	# "vendors.codex_values".
	var with_values: bool = Rules.flag("vendors.codex_values", true) and items.has_method("aspect_ranks")
	var vf: Dictionary = S._s(COP_V2, "AspectMajorValue_Text")
	var rkf: Dictionary = S._s(COP_V2, "RankNumber_Text")
	var nvs: Dictionary = S._s(COP_V2, "NameValue_Container_Stack")
	var name_h: float = S._num(S._s(COP_V2, "NameStack"), "nHeight", 36.0)
	var pad_top: float = S._num(ns, "flTop", 15.0)
	var pad_bottom: float = S._num(ns, "flBottom", 15.0)
	var text_w: float = maxf(0.0, sc.size.x - bar_w - S._num(ns, "nLeft", 115.0) - S._num(ns, "nRight", 15.0))
	var vfont := dlg.font(int(S._num(vf, "snoFont", FONT)))
	var vsize := int(S._num(vf, "dwFontSize", 18))
	var colors: Dictionary = GameText.font_colors(storage)
	var heads := {}                      # the first aspect of a section -> the section
	if Rules.flag("vendors.codex_sections", true):
		var sections := CodexSections.of(storage, choices, func(affix): return items._aspect_affixes.get(affix, {}))
		choices = []
		for one in sections:
			heads[int(one.aspects[0].affix)] = one
			choices.append_array(one.aspects)
	var under_head: Array = []
	for a in choices:
		if heads.has(int(a.affix)):
			under_head = []
			stack.add_child(_codex_head(heads[int(a.affix)], under_head, sc.size.x - bar_w))
		var e := Button.new()
		e.focus_mode = Control.FOCUS_NONE
		var ranks: Dictionary = items.aspect_ranks(int(a.affix), _imprint_on) if with_values else {}
		# the power's own text for the codex (CodexDesc: the keys "codex_*") where
		# items.aspect_ranks gives it, else the line the thing shows
		var pre := "codex_" if String(ranks.get("codex_markup", ranks.get("codex_text", ""))) != "" else ""
		var line := String(ranks.get(pre + "markup", ranks.get(pre + "text", "")))
		if not ranks.is_empty() and String(ranks.get(pre + "text_min", "")) == String(ranks.get(pre + "text_max", "")) and String(ranks.get(pre + "markup_min", "")) != "":
			line = String(ranks.get(pre + "markup_min"))     # the same at every rank: one line, no range
		var line_h := 0.0
		if line != "" and vfont != null:
			line_h = vfont.get_multiline_string_size(GameText.plain(line), HORIZONTAL_ALIGNMENT_LEFT, text_w, vsize).y
		var row_h: float = maxf(eh, pad_top + name_h + S._num(nvs, "nStackSpacing", 2.0) + line_h + pad_bottom) if line != "" else eh
		e.custom_minimum_size = Vector2(0, row_h)
		e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for st in ["normal", "hover", "pressed", "focus"]:
			e.add_theme_stylebox_override(st, plate if plate != null else StyleBoxEmpty.new())
		S._picture(e, S._img(S._s(COP_V2, "PowerIcon_BG"), "hImageFrame"), Rect2(Vector2.ZERO, icon_box))
		S._picture(e, dlg.image(int(a.get("icon", 0))) if int(a.get("icon", 0)) != 0 else null, Rect2((icon_box - isz) * 0.5 + Vector2(0, S._num(pi, "nTop", -2.0)), isz))
		var nl: Label = S._label(int(S._num(nf, "snoFont", FONT)), int(S._num(nf, "dwFontSize", PRICE_SIZE)), S._color(nf, "rgbaForeground", TEXT_COLOR))
		var n := GameText.plain(String(storage.text(int(a.affix), "Name")))
		nl.text = n if n != "" else String(storage.sno_info(int(a.affix)).get("name", ""))
		nl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		nl.clip_text = true
		nl.position = Vector2(S._num(ns, "nLeft", 115.0), 0 if line == "" else pad_top)
		nl.size = Vector2(text_w, eh if line == "" else name_h)
		e.add_child(nl)
		if line != "":
			var rt := RichTextLabel.new()
			rt.mouse_filter = Control.MOUSE_FILTER_IGNORE
			rt.scroll_active = false
			rt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			for key in ["normal_font", "bold_font", "italics_font", "bold_italics_font"]:
				if vfont != null:
					rt.add_theme_font_override(key, vfont)
				rt.add_theme_font_size_override(key + "_size", vsize)
			rt.add_theme_color_override("default_color", S._color(vf, "rgbaForeground", DIM_COLOR))
			GameText.fill(rt, line, {
				"colors": colors,
				"icon": func(n2: String): return dlg.image(GameText.token_hash(n2, false)),
				"icon_height": float(vsize),
			})
			rt.position = Vector2(S._num(ns, "nLeft", 115.0), pad_top + name_h + S._num(nvs, "nStackSpacing", 2.0))
			rt.size = Vector2(text_w, line_h + 4.0)
			e.add_child(rt)
		var top_rank := int(ranks.get("max_rank", 0))
		if top_rank > 0 and bool(ranks.get("by_rank", false)):
			var held := top_rank if Rules.flag("vendors.codex_rank_max", true) else 1
			var own := String(S._text_by_hash(rkf.get("hText"), {"s1": str(held), "s2": str(top_rank)}))
			var rl: Label = S._label(int(S._num(rkf, "snoFont", FONT)), int(S._num(rkf, "dwFontSize", 16)), S._color(rkf, "rgbaForeground", TEXT_COLOR))
			rl.text = own if own != "" and not own.contains("{") else "%d/%d" % [held, top_rank]
			rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			var rh: float = S._num(rkf, "nHeight", 25.0)
			var rw: float = rl.get_minimum_size().x + S._num(rkf, "flTextPaddingL", 15.0) + S._num(rkf, "flTextPaddingR", 3.0)
			var rat := Rect2(icon_box.x - S._num(rkf, "nRight", 7.0) - rw, icon_box.y - S._num(rkf, "nBottom", 7.0) - rh, rw, rh)
			S._picture(e, S._img(rkf, "hImageFrame"), rat)
			rl.position = rat.position
			rl.size = Vector2(rw - S._num(rkf, "flTextPaddingR", 3.0), rh)
			e.add_child(rl)
		S._sounds(e, S._s(COP_V2, "Power_RadioButton"))      # the row's button in Template_AspectPowerEntry
		e.pressed.connect(_codex_pick.bind(int(a.affix)))
		stack.add_child(e)
		_codex_entries.append(e)
		e.set_meta("says", nl.text + "\n" + GameText.plain(line))
		e.set_meta("tags", CodexFilter.of(storage, items._aspect_affixes.get(int(a.affix), {})))
		under_head.append(e)
	if choices.is_empty():
		var none: Label = _label(PRICE_SIZE, DIM_COLOR)
		none.text = GameText.plain(String(storage.text(270735, "Imbue_EmptyCodex")))
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		none.custom_minimum_size = Vector2(sc.size.x, 0)
		stack.add_child(none)
	# the legend's close button (CloseBtn: ButtonLegend's text), in the room under the stack
	var cf: Dictionary = S._s(CRAFT, "CloseBtn")
	var cb: Button = S._text_button(cf, S._text_by_hash(cf.get("hText")))
	cb.size = Vector2(S._num(cf, "nWidth", 200.0), minf(under - 16.0, maxf(S._num(cf, "nHeight", 0.0), S._num(cf, "nMinHeight", 48.0))))
	cb.position = Vector2((w - cb.size.x) * 0.5, h - under + (under - cb.size.y) * 0.5)
	cb.clip_text = true
	cb.pressed.connect(_codex_close)
	box.add_child(cb)


# A line of a slot tab by its style: the record's text, centred, wrapped.
func _slot_label(f: Dictionary) -> Label:
	var l: Label = _stash._label(int(_stash._num(f, "snoFont", FONT)), int(_stash._num(f, "dwFontSize", PRICE_SIZE)), _stash._color(f, "rgbaForeground", DIM_COLOR))
	l.text = _stash._text_by_hash(f.get("hText"))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


# OURS: the room such a line gets, two lines of its font at the style's line advance.
func _two_lines(f: Dictionary) -> float:
	return 2.0 * _stash._num(f, "dwFontSize", PRICE_SIZE) * _stash._num(f, "flTextAdvanceScalar", 1.1)


# The tabs whose works are crafting.gd's: a thing is chosen (in the list or in the bag), then
# what is done to it. The tab's template is drawn by ui_craft_tabs.gd; with the rule
# "vendors.work_templates" off, or without a template, a list of rows (OURS).
var _work_on := {}
func _works() -> bool:
	return String(_service.get("kind", "")) in ["temper", "masterwork", "cube"]


func _fill_works(have: int) -> void:
	if not _work_on.is_empty():
		var todo: Array = vendors.crafting.works(_service, inventory, _work_on)
		_thing_row({"work_back": true, "instance": _work_on}, _work_on, 0, have)   # back to the list
		for w in todo:
			var r := _new_row({"work": w})
			var result := int(w.recipe.get("result", -1))
			r.icon.texture = _icon({"sno": result}) if result > 0 else _icon(_work_on)
			r.name_label.text = String(w.name)
			var cost: int = vendors.recipe_cost(w.recipe, int(_work_on.get("power", 0)))
			r.price_label.text = _number(cost) if cost > 0 else ""
			if cost > have:
				r.price_label.add_theme_color_override("font_color", LACK_COLOR)
			_row_needs(r, w.recipe, _work_on)
			if String(w.why) != "":
				r.payload["short"] = w.why
				r.name_label.add_theme_color_override("font_color", DIM_COLOR)
			_rows.add_child(r)
		return
	for inst in _things():
		if vendors.crafting.takes_in(_service, inst):
			_thing_row({"work_on": inst, "instance": inst}, inst, 0, have)


# The work of a row done; the thing stays chosen, one that was given for another goes.
func _do_work(work: Dictionary) -> Dictionary:
	_crafts += 1
	var res: Dictionary = vendors.crafting.do(work, inventory, _work_on, _level(), hash([actor, _crafts]))
	if res.has("error"):
		return res
	_say(actor, "crafted")
	_recipe = work.recipe                                # whom the signal tells reads it here
	crafted.emit({"made": res.thing, "left": res.left})
	_recipe = {}
	if bool(res.changed):
		did.emit("worked", res.thing)
	else:
		_work_on = {}
	return res


func _tab_picks() -> bool:
	return _works() or _tab_toggle != null or (_tab_slot_icon != null and is_instance_valid(_tab_slot_icon))


func _fill_things() -> void:
	_clear_rows()
	var kind := String(_service.get("kind", ""))
	var have := int(inventory.gold())
	var slotted := _tab_slot_icon != null and is_instance_valid(_tab_slot_icon)
	if _works():
		if _craft != null:
			_craft.fill()
		else:
			_fill_works(have)
		_note.text = ""
		_take_drops(_panel)
		return
	if slotted:
		var on: Dictionary = _enchant_on if kind == "enchant" else (_socket_on if kind == "add_socket" else _imprint_on)
		_tab_slot_icon.texture = _icon(on) if not on.is_empty() else null
		if kind == "add_socket":
			if _tab_slot_line != null and is_instance_valid(_tab_slot_line):
				_tab_slot_line.visible = on.is_empty()
			if _tab_slot_made != null and is_instance_valid(_tab_slot_made):
				_tab_slot_made.texture = _icon(on) if not on.is_empty() else null
			_pay_write(vendors.service_recipe(_service), on, true, "AddSocketCost", "Jeweler_Purchase_AddSocket")
			_note.text = ""
			_take_drops(_panel)
			return
		if _tab_slot_line != null and is_instance_valid(_tab_slot_line):
			_tab_slot_line.visible = on.is_empty()
		if _tab_slot_hint != null and is_instance_valid(_tab_slot_hint):
			_tab_slot_hint.visible = not on.is_empty()
		if _tab_slot_made != null and is_instance_valid(_tab_slot_made):
			_tab_slot_made.texture = _icon(on) if not on.is_empty() else null
		if _affix_button != null and is_instance_valid(_affix_button):
			_affix_button.disabled = on.is_empty()
		if kind == "imprint" and _codex_on():            # the aspect is chosen in the codex
			if on.is_empty():
				_codex_affix = 0
			# OURS: the preview slot is empty until an aspect is chosen (nothing to preview)
			if _tab_slot_made != null and is_instance_valid(_tab_slot_made) and _codex_preview().is_empty():
				_tab_slot_made.texture = null
			_codex_refresh()
			_note.text = ""
			_take_drops(_panel)
			return
		if on.is_empty() and kind == "enchant" and _enchant_entries_on():
			_pay_write({}, {}, false, "EnchantCost", "Essence_Purchase_AffixRerolling")
		if on.is_empty():                                # the thing is picked in the bag
			_note.text = ""
			_take_drops(_panel)
			return
	if kind == "enchant" and not _enchant_on.is_empty() and _enchant_entries_on():
		_fill_enchant_entries()
		_note.text = ""
		_take_drops(_panel)
		return
	if kind == "enchant" and not _enchant_on.is_empty():
		var asked: Dictionary = vendors.enchant_recipe(_service, _enchant_on)
		for c in vendors.enchant_choices(_enchant_on):
			var r := _new_row({"enchant_line": int(c.index)})
			r.icon.texture = _icon(_enchant_on)
			r.name_label.text = String(c.text)
			r.price_label.text = _number(int(asked.cost)) if int(asked.cost) > 0 else ""
			if int(asked.cost) > have:
				r.price_label.add_theme_color_override("font_color", LACK_COLOR)
			_row_needs(r, asked, _enchant_on)
			_row_short(r, asked, _enchant_on)
			_rows.add_child(r)
		_note.text = "" if slotted else String(_enchant_on.get("name", ""))
		_take_drops(_panel)
		return
	if kind == "unsocket" and _tab_toggle != null:        # the thing is picked in the bag
		_note.text = ""
		_take_drops(_panel)
		return
	var imprint_recipe: Dictionary = vendors.imprint_recipe(_service) if kind == "imprint" else {}
	if kind == "imprint" and not _imprint_on.is_empty():
		for a in vendors.imprint_choices(_imprint_on):
			var r := _new_row({"imprint_affix": int(a.affix)})
			r.icon.texture = dlg.image(int(a.get("icon", 0))) if int(a.get("icon", 0)) != 0 else null
			var n := GameText.plain(String(storage.text(int(a.affix), "Name")))
			r.name_label.text = n if n != "" else String(storage.sno_info(int(a.affix)).get("name", ""))
			var cost: int = vendors.recipe_cost(imprint_recipe, int(_imprint_on.get("power", 0))) if not imprint_recipe.is_empty() else 0
			r.price_label.text = _number(cost) if cost > 0 else ""
			if cost > have:
				r.price_label.add_theme_color_override("font_color", LACK_COLOR)
			_row_needs(r, imprint_recipe, _imprint_on)
			_row_short(r, imprint_recipe, _imprint_on)
			_rows.add_child(r)
		_note.text = "" if slotted else String(_imprint_on.get("name", ""))
		_take_drops(_panel)
		return
	var recipe: Dictionary = vendors.service_recipe(_service) if kind != "imprint" else imprint_recipe
	for inst in _things():
		var cost: int = vendors.recipe_cost(recipe, int(inst.get("power", 0))) if not recipe.is_empty() else 0
		var gems: Array = inst.get("gems", [])
		if kind == "add_socket" and int(inst.get("sockets", 0)) < int(items.max_sockets(inst)):
			var r := _thing_row({"socket_on": inst, "instance": inst}, inst, cost, have)
			_row_needs(r, recipe, inst)
			r.name_label.text = "%s  %d / %d" % [String(inst.get("name", "")), int(inst.get("sockets", 0)), int(items.max_sockets(inst))]
		elif kind == "unsocket":
			for i in gems.size():
				if int(gems[i]) > 0:
					var r := _thing_row({"unsocket_on": inst, "socket": i, "instance": inst}, inst, cost, have)
					_row_needs(r, recipe, inst)
					r.name_label.text = "%s: %s" % [String(inst.get("name", "")), String(items.item(int(gems[i])).get("name", ""))]
		elif kind == "imprint" and not vendors.imprint_choices(inst).is_empty():
			_row_needs(_thing_row({"imprint_on": inst, "instance": inst}, inst, cost, have), recipe, inst)
		elif kind == "enchant" and not vendors.enchant_choices(inst).is_empty():
			var asked: Dictionary = vendors.enchant_recipe(_service, inst)
			_row_needs(_thing_row({"enchant_on": inst, "instance": inst}, inst, int(asked.cost), have), asked, inst)
	_note.text = ""
	_take_drops(_panel)


# A row whose work cannot be paid (the gold or a material is short): its name dimmed, the
# lacking part red by _row_needs and the price's colour, and a click on it does nothing
# (_act). OURS, the dimming: the tab's template has no row of its own for these lists.
func _row_short(r: Row, recipe: Dictionary, inst: Dictionary) -> void:
	var why: String = vendors._affords(recipe, inventory, int(inst.get("power", 0)), inst)
	if why != "":
		r.payload["short"] = why
		r.name_label.add_theme_color_override("font_color", DIM_COLOR)


func _thing_row(payload: Dictionary, inst: Dictionary, cost: int, have: int) -> Row:
	var r := _new_row(payload)
	r.icon.texture = _icon(inst)
	r.name_label.text = String(inst.get("name", ""))
	r.name_label.add_theme_color_override("font_color", _quality_color(int(inst.get("quality", 0))))
	r.price_label.text = _number(cost) if cost > 0 else ""
	if cost > have:
		r.price_label.add_theme_color_override("font_color", LACK_COLOR)
	_rows.add_child(r)
	return r


# The materials a recipe asks (for the thing a service works on, else at `power`), on the
# price's line left of the gold: "25 Zasnuty kryształ"; red only when one of them is short
# (the gold is red by itself when the gold is short).
func _row_needs(r: Row, recipe: Dictionary, inst: Dictionary, power := -1) -> void:
	if recipe.is_empty():
		return
	var parts: PackedStringArray = []
	var short := false
	for n in vendors.needs(recipe, inventory, power if power >= 0 else int(inst.get("power", 0)), inst):
		# the name, then "have/need" by the craftsmen's text NumberOfMaterials (list 270735:
		# "{s1}<line break>/{s2}"; on one line here, the row is ours); the names have no
		# forms for a number
		var own := String(storage.text(270735, "NumberOfMaterials")).replace("{s1}", _number(int(n.have))).replace("{s2}", _number(int(n.need))).replace("\r", "").replace("\n", "")
		if own == "":
			parts.append("%s %s" % [_number(int(n.need)), String(n.name)])
		else:
			parts.append("%s %s" % [String(n.name), GameText.plain(own)])
		short = short or int(n.have) < int(n.need)
	r.needs_label.text = ", ".join(parts)
	r.needs_label.add_theme_color_override("font_color", LACK_COLOR if short else TEXT_COLOR)


# The salvage tab: a row per thing of the bag that can be taken apart, with what it gives
# (vendors.salvage_yield) in the price's place; a right click or a double click takes it apart.
func _fill_salvage() -> void:
	_clear_rows()
	if _tab_toggle != null:                              # the things are picked in the bag
		_note.text = ""
		_write_tab_buttons()
		return
	var cells: Array = inventory.cells(int(inventory.TAB_GEAR))
	for i in cells.size():
		var inst: Dictionary = cells[i]
		var given: Array = _salvages(inst) if not inst.is_empty() else []
		if given.is_empty():
			continue
		var r := _new_row({"salvage": i, "instance": inst})
		r.icon.texture = _icon(inst)
		r.name_label.text = String(inst.get("name", ""))
		r.name_label.add_theme_color_override("font_color", _quality_color(int(inst.get("quality", 0))))
		var parts := PackedStringArray()
		for g in given:
			parts.append("%d × %s" % [int(g.count), String(g.name)])
		r.price_label.text = ", ".join(parts)
		_rows.add_child(r)
	_note.text = ""
	_write_tab_buttons()
	_take_drops(_panel)


# The repair tab: a row that repairs everything (the service's name, the whole price) and a row
# per thing that wants it (vendors.repairable); a right click or a double click repairs.
func _fill_repair() -> void:
	_clear_rows()
	if _tab_toggle != null:                              # the things are picked in the bag
		_note.text = ""
		_write_tab_buttons()
		return
	var list: Array = vendors.repairable(inventory)
	var have := int(inventory.gold())
	# the row for all of them only where the tab's own panel brought no such button
	if not list.is_empty() and not _tab_buttons.any(func(e): return String(e.what) == "repair_all"):
		var all := _new_row({"repair_all": true})
		# "Wszystkie przedmioty: {s1}" of the list Crafting; the cost stands in the row's price
		var all_text := GameText.plain(String(storage.text(vendors.CRAFT_TEXTS, "RepairAll")).replace("{s1}", "")).strip_edges().trim_suffix(":")
		all.name_label.text = all_text if all_text != "" else String(_service.get("name", ""))
		var total: int = vendors.repair_all_cost(inventory)
		all.price_label.text = _number(total)
		if total > have:
			all.price_label.add_theme_color_override("font_color", LACK_COLOR)
		_rows.add_child(all)
	for inst in list:
		var r := _new_row({"repair": inst, "instance": inst})
		r.icon.texture = _icon(inst)
		r.name_label.text = "%s  %d%%" % [String(inst.get("name", "")), int(round(vendors.durability(inst) * 100.0))]
		r.name_label.add_theme_color_override("font_color", LACK_COLOR if vendors.durability_low(inst) else _quality_color(int(inst.get("quality", 0))))
		var cost: int = vendors.repair_cost(inst)
		r.price_label.text = _number(cost)
		if cost > have:
			r.price_label.add_theme_color_override("font_color", LACK_COLOR)
		_rows.add_child(r)
	_note.text = "%s %s" % [GameText.plain(String(storage.text(SHOP_TEXTS, "Repair_Cost"))), _number(vendors.repair_all_cost(inventory))] if not list.is_empty() else ""
	if not _tab_buttons.is_empty():
		_note.text = ""                                  # the tab's own buttons carry the prices
	_write_tab_buttons()
	_take_drops(_panel)


# The chosen recipe's needs: each ingredient "name  have / need" (red when short), the gold, and
# the button that makes it (its text is the service's own name).
func _fill_detail() -> void:
	for ch in _detail.get_children():
		_detail.remove_child(ch)
		ch.queue_free()
	if _tab_at.has("title"):                             # the left column names the chosen recipe
		_title.text = String(_recipe.get("name", ""))
		_subtitle.text = ""
	if _recipe.is_empty():
		return
	var power: int = items.level_power(_level())
	var head := _label(NAME_SIZE, TEXT_COLOR)
	head.text = String(_recipe.get("name", ""))
	_detail.add_child(head)
	for ing in _recipe.get("ingredients", []):
		if int(ing.condition) > 0:
			continue
		var need: int = vendors.ingredient_count(ing, power)
		var have: int = vendors.owned(ing, inventory)
		var l := _label(PRICE_SIZE, TEXT_COLOR if have >= need else LACK_COLOR)
		l.text = "%s  %s / %s" % [String(ing.get("name", "")), _number(have), _number(need)]
		_detail.add_child(l)
	var cost: int = vendors.recipe_cost(_recipe, power) + vendors.crafter_tier_cost(_recipe)
	if cost > 0:
		var g := _label(PRICE_SIZE, GOLD_COLOR if int(inventory.gold()) >= cost else LACK_COLOR)
		g.text = _number(cost)
		_detail.add_child(g)
	var b := Button.new()
	b.text = String(_service.get("name", ""))
	b.focus_mode = Control.FOCUS_NONE
	b.disabled = vendors.can_craft(_recipe, inventory, _level()) != ""
	b.pressed.connect(_make_recipe)
	_detail.add_child(b)


func _make_recipe() -> void:
	if _recipe.is_empty():
		return
	_crafts += 1
	var res: Dictionary = vendors.craft(_recipe, inventory, _level(), hash([actor, _crafts]))
	if res.has("error"):
		return
	_say(actor, "crafted")
	crafted.emit(res)
	_fill_detail()
	_refresh_money()


# ---- the mouse ----

var _mouse_at := Vector2(-1, -1)              # the mouse's last place, in the viewport's pixels
var _tip_row: Row = null                      # the row whose tooltip was asked last
var _retip_asked := false

# OURS (rule "vendors.tip_follows_scroll"): the list moved under a mouse that stands still; once
# the rows have their new places the tooltip is the one of the row now under the mouse (none
# there: no tooltip).
func _retip_later() -> void:
	if _retip_asked or not is_inside_tree() or not Rules.flag("vendors.tip_follows_scroll", true):
		return
	_retip_asked = true
	await get_tree().process_frame
	_retip_asked = false
	if not visible or not is_instance_valid(_scroll) or (_codex_veil != null and is_instance_valid(_codex_veil)):
		return
	var r := _row_under(_mouse_at)
	if r == null:
		_tip.visible = false
	elif is_instance_valid(_tip_row) and r == _tip_row and _tip.visible:
		_place_tip(r)                                    # the same row, at its new place
	else:
		_hovered(r)


# The list's row at a place of the viewport, null when none is seen there.
func _row_under(at: Vector2) -> Row:
	if not Rect2(Vector2.ZERO, _scroll.size).has_point(_scroll.get_global_transform_with_canvas().affine_inverse() * at):
		return null
	var bar := _scroll.get_v_scroll_bar()
	if bar.visible and Rect2(Vector2.ZERO, bar.size).has_point(bar.get_global_transform_with_canvas().affine_inverse() * at):
		return null
	for ch in _rows.get_children():
		if ch is Row and (ch as Row).visible and Rect2(Vector2.ZERO, (ch as Row).size).has_point((ch as Row).get_global_transform_with_canvas().affine_inverse() * at):
			return ch
	return null


func _hovered(r: Row) -> void:
	_tip_row = r
	_settle()
	if r.payload.has("instance"):
		_show_tip(r, r.payload.instance)
	elif r.payload.has("recipe") and int(r.payload.recipe.get("result", -1)) > 0:
		_show_tip(r, items.item(int(r.payload.recipe.result)))


func _unhovered(_r: Row) -> void:
	_tip.visible = false


func _chosen(r: Row) -> void:
	if r.payload.has("recipe"):
		_recipe = r.payload.recipe
		_fill_detail()


# Right click or double click: buys a piece of goods, takes a sold thing back, picks a recipe.
func _act(r: Row) -> void:
	_settle()
	if actor <= 0:
		return
	if r.payload.has("buyback"):
		if vendors.buy_back(int(r.payload.buyback), inventory) == "":
			_say(actor, "buyback")
			_tip.visible = false
			_fill_buyback()
			_fill_goods()
	elif r.payload.has("socket_on") or r.payload.has("unsocket_on") or r.payload.has("enchant_on") or r.payload.has("enchant_line") or r.payload.has("imprint_on") or r.payload.has("imprint_affix"):
		var done := false
		if r.payload.has("socket_on"):
			done = vendors.add_socket(_service, inventory, r.payload.socket_on) == ""
		elif r.payload.has("unsocket_on"):
			done = vendors.unsocket(_service, inventory, r.payload.unsocket_on, int(r.payload.socket), _level()) == ""
		elif r.payload.has("imprint_on"):
			_imprint_on = r.payload.imprint_on
		elif r.payload.has("enchant_on"):
			_enchant_on = r.payload.enchant_on
		elif r.payload.has("short"):
			return
		elif r.payload.has("enchant_line"):
			_crafts += 1
			done = vendors.enchant(_service, inventory, _enchant_on, int(r.payload.enchant_line), hash([actor, _crafts])) == ""
			if done:
				_enchant_on = {}
		else:
			_crafts += 1
			done = vendors.imprint(_service, inventory, _imprint_on, int(r.payload.imprint_affix), hash([actor, _crafts])) == ""
			if done:
				_imprint_on = {}
		if done:
			_say(actor, "crafted")
			did.emit("socket" if r.payload.has("socket_on") else ("unsocket" if r.payload.has("unsocket_on") else ("enchant" if r.payload.has("enchant_line") else "imprint")),
				r.payload.get("socket_on", r.payload.get("unsocket_on", {})))
		_tip.visible = false
		_refresh_money()
		_fill_things()
		_layout()
	elif r.payload.has("work_on") or r.payload.has("work_back") or r.payload.has("work"):
		if r.payload.has("short"):
			return
		if r.payload.has("work"):
			_do_work(r.payload.work)
		else:
			_work_on = r.payload.get("work_on", {})
		_tip.visible = false
		_refresh_money()
		_fill_things()
		_layout()
	elif r.payload.has("salvage"):
		var gone: Dictionary = inventory.cell(int(inventory.TAB_GEAR), int(r.payload.salvage))
		if not vendors.salvage(inventory, int(inventory.TAB_GEAR), int(r.payload.salvage)).has("error"):
			did.emit("salvage", gone)
			_say(actor, "salvaged")
			_tip.visible = false
			_fill_salvage()
			_layout()
	elif r.payload.has("repair_all") or r.payload.has("repair"):
		var mended: Array = vendors.repairable(inventory) if r.payload.has("repair_all") else [r.payload.repair]
		var why: String = vendors.repair_all(inventory) if r.payload.has("repair_all") else vendors.repair(inventory, r.payload.repair)
		if why == "":
			did.emit("repair_all" if r.payload.has("repair_all") else "repair", mended[0] if not mended.is_empty() and mended[0] is Dictionary else {})
			_tip.visible = false
			_refresh_money()
			_fill_repair()
			_layout()
	elif r.payload.has("recipe"):
		_chosen(r)
	elif r.payload.has("instance"):
		var inst: Dictionary = r.payload.instance
		if vendors.buy(actor, inst, inventory) == "":
			_say(actor, "bought")
			_tip.visible = false
			bought.emit(inst)
			_fill_goods()
	_refresh_money()


## Whether a drag over the shop's panel is a thing of the bag the shop buys.
func can_sell_drop(data: Variant) -> bool:
	if not visible or actor <= 0 or not (vendors.category(actor) in ["vendor", "stash"] or _tab_picks()):
		return false
	if not (data is Dictionary) or not data.has("inventory_cell"):
		return false
	var c = data.inventory_cell
	if c == null or not ("tab" in c) or int(c.tab) < 0:
		return false                                     # a worn thing is taken off first
	if vendors.category(actor) == "stash":
		return _stash.can_drop(data)
	return vendors.price_sell(inventory.cell(int(c.tab), int(c.index))) > 0


func sell_drop(data: Variant) -> void:
	if can_sell_drop(data):
		sell_cell(int(data.inventory_cell.tab), int(data.inventory_cell.index))


## Sells a cell of the bag to the open shop; "" when done (see vendors.sell).
func sell_cell(tab: int, index: int) -> String:
	if not visible or actor <= 0:
		return "no_shop"
	_settle()
	if vendors.category(actor) == "stash":
		return _stash.put(tab, index)
	if vendors.category(actor) == "crafter":             # a thing let go over a tab with the anvil
		return "" if _tab_picks() and _tab_take("", tab, index) else "no_use"
	var inst: Dictionary = inventory.cell(tab, index)
	var why: String = vendors.sell(actor, inventory, tab, index)
	if why == "":
		_say(actor, "sold")
		sold.emit(inst)
		_fill_buyback()
		_fill_goods()
		_refresh_money()
	return why


# ---- pictures, colours, numbers ----

# An item's picture for the hero's class and body (items.icon_for), cut from the sheet
# ui_dialog.gd keeps (the same way as ui_inventory.gd).
func _icon(inst: Dictionary) -> Texture2D:
	var sno := int(inst.get("sno", 0))
	if sno <= 0:
		return null
	if _icons.has(sno):
		return _icons[sno]
	var ic: Dictionary = items.icon_for(sno, _class(), bool(hero.get("female", false)))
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


# Ours: thousands apart by a thin space (as ui_inventory.gd).
func _number(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "\u00a0" + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


# ---- the tooltip ----
# The lines of items.tooltip, drawn with the game's markup (GameText.fill), then the price: what
# the shop asks for a piece of goods. Ours: the box (as ui_inventory.gd), beside the row.

func _make_tip() -> void:
	_tip = PanelContainer.new()
	_tip.visible = false
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.z_index = 10
	var sb: StyleBox = dlg.tiled_stylebox(TOOLTIP_STYLE)
	if sb == null:
		var flat := StyleBoxFlat.new()
		flat.bg_color = Color(0.04, 0.035, 0.03, 0.96)
		flat.border_color = Color(0.45, 0.38, 0.28)
		flat.set_border_width_all(2)
		sb = flat
	sb.content_margin_left = TIP_MARGIN
	sb.content_margin_right = TIP_MARGIN
	sb.content_margin_top = TIP_MARGIN
	sb.content_margin_bottom = TIP_MARGIN
	_tip.add_theme_stylebox_override("panel", sb)
	_tip_box = VBoxContainer.new()
	_tip_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip_box.add_theme_constant_override("separation", 2)
	_tip.add_child(_tip_box)
	add_child(_tip)


func _show_tip(r: Control, inst: Dictionary) -> void:
	if inst.is_empty():
		_tip.visible = false
		return
	for ch in _tip_box.get_children():
		_tip_box.remove_child(ch)
		ch.queue_free()
	var k := size.y / UiDialog.DESIGN.y if size.y > 0 else 1.0
	var f := dlg.font(FONT)
	var colors: Dictionary = GameText.font_colors(storage)
	for line in items.tooltip(inst):
		var kind := String(line.get("kind", ""))
		if kind == "separator":
			var gap := Control.new()
			gap.custom_minimum_size = Vector2(0, 10 * k)
			gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_tip_box.add_child(gap)
			continue
		if kind == "value" and inst.has("price"):
			continue                                     # the shop's price stands in its place
		var rt := RichTextLabel.new()
		rt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rt.fit_content = true
		rt.scroll_active = false
		rt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rt.custom_minimum_size = Vector2(TIP_WIDTH * k, 0)
		var fs := roundi((TIP_NAME_SIZE if kind == "name" else TIP_TEXT_SIZE) * k)
		for key in ["normal_font", "bold_font", "italics_font", "bold_italics_font"]:
			if f != null:
				rt.add_theme_font_override(key, f)
			rt.add_theme_font_size_override(key + "_size", fs)
		var col: Color = LINE_COLORS.get(kind, TEXT_COLOR)
		if kind == "name":
			col = _quality_color(int(inst.get("quality", 0)))
		rt.add_theme_color_override("default_color", col)
		GameText.fill(rt, String(line.get("markup", line.get("text", ""))), {
			"colors": colors,
			"icon": func(n: String): return dlg.image(GameText.token_hash(n, false)),
			"icon_height": float(fs),
		})
		_tip_box.add_child(rt)
	if inst.has("price"):
		var p := _label(roundi(TIP_TEXT_SIZE * k), GOLD_COLOR)
		p.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		p.text = _number(int(inst.price))
		_tip_box.add_child(p)
	_tip.visible = true
	_tip.reset_size()
	_place_tip.call_deferred(r)


func _place_tip(r: Control) -> void:
	if not is_instance_valid(r) or not _tip.visible:
		return
	_tip.reset_size()
	var at: Rect2 = r.get_global_rect()
	var mine: Rect2 = get_global_rect()
	var p := Vector2(at.end.x + 12, at.position.y)
	if p.x + _tip.size.x > mine.end.x:
		p.x = at.position.x - _tip.size.x - 12
	p.y = clampf(p.y, mine.position.y + 8, maxf(mine.position.y + 8, mine.end.y - _tip.size.y - 8))
	_tip.global_position = p
