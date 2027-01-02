# The chest's window (the actor Stash): the tabs of chests, the grid of the shown tab, the filters
# and the search field, at the left of the screen with the character panel at the right (the
# window of ui_inventory.gd, opened beside it by the caller). ui_vendor.gd owns it and shows it
# for an actor of the category "stash"; what the chest holds is viewer/vendors.gd's (stash_*).
#
# What is the game's and what is ours:
#   The game's window is the dialog Stash (group 46, 4044): Template_StashContainer holds
#   StashContainer (the style PanelStyle_Container of StyleWindows 207620: 780 wide, here at the
#   left; nTop 80, nBottom 65) with
#     Title            the style ModalHeader of ModalNotifications 52352 (the plate Modal_Header,
#                      the font ExocetMedium 30, capitals), the text Stash.StashTitle
#     stash_wrapper    PanelStyle_Content (23 off each side), nTop 67, nHeight 970
#       Stash_Tabs_Container (nTop 14) > stash_tabs: a row, nStackSpacing 3, of Stash_tab_1..10,
#                      instances of StashShared's (660459) Template_StashShared_Tab (66 x 60, the
#                      plates BtnTab_*, the chest's picture 48 x 48 at 10, 9) and Stash_Tab_Purchase
#                      (Style_StashShared_PurchaseTab: 60 x 60, its frame and the plus)
#       Stash_Title_BG (Style_StashShared_GridTitleTextStack: nTop 90, 55 high, 25 off each side;
#                      the plate Banner_ListTitle_Full): Sort_Stash (StyleButtons' SortBag),
#                      Stash_ChestTitle_Edit (ClanBank.ChestNumber "Skrzynia {s1}"), Edit_Button
#                      (StyleButtons' PanelIntegratedButton, Stash.EditTab)
#       Stash_Bag      Style_StashShared_BagContainer: nTop 153, 680 x 540, the plate Simple_Container
#       Stash_Filter   270 high at the bottom, the plate Banner_Texture; Filter_Stack (20 / 15 off
#                      the sides, Simple_Container): the title (StyleWindows'
#                      BannerTemplate_ListTitle_Full, Stash.Filters), Filter_Buttons (check boxes
#                      42 x 42, spacing 8, two dividers), TextFilter (Controls' EditInputBox,
#                      the placeholder Stash.SearchBarPlaceholder, the magnifying glass)
#     framing          StyleWindows' PanelTemplate_Framing (the plate PanelFrame, ClosePanel)
#   From those records come: every size and place named above, the plates, pictures, fonts,
#   colours and texts, which filter buttons there are (the ones with bActive 0 are left out:
#   common, sacred, crafting) and their numbers (szIDGeneric01).
#   OURS: putting the parts on the screen (the records' trees lean on templates and styles of
#   five dialogs; they are read here field by field and the parts placed by hand), the grid's
#   cells (10 across, rule "vendors.stash_columns"; the game's cell is drawn by its code), the
#   wash of a quality's colour behind a thing, the places inside the filter box, what a filter
#   does (a thing that does not pass is dimmed and each tab shows how many of its things pass:
#   the template's FilterQualifiedCount), the page that buys a tab (the record's PurchaseTab:
#   its text and a button with the price), the small window that names a tab (the record's
#   Stash_EditTabs_Overlay without its list of pictures, which the game's code fills).
#   The mouse: a right click or a double click on a thing takes it into the bag; a thing dragged
#   from the bag onto a cell, the window or a tab is put there; a thing dragged inside the chest
#   moves (onto a tab: to that tab's first free cell).
extends Control

signal did(what: String, instance: Dictionary)   # "stash_put", "stash_take": for item_sound.gd
signal close_asked
signal button_sounded(kind: String, sound: int)   # a button's sound asked for: for checks

const UiDialog = preload("res://viewer/ui_dialog.gd")
const Caret = preload("res://viewer/caret.gd")
const GameText = preload("res://viewer/game_text.gd")
const Rules = preload("res://viewer/rules.gd")
const ItemPlate = preload("res://viewer/ui_item_plate.gd")
const UiSound = preload("res://viewer/ui_sound.gd")    # plays a sound's record

const DIALOG := 4044                          # Stash
const SHARED := 660459                        # StashShared
const WINDOWS := 207620                       # StyleWindows
const BUTTONS := 3944                         # StyleButtons
const MODALS := 52352                         # ModalNotifications
const CONTROLS := 468977                      # Controls
const SHOP := 4038                            # Shop: the shell of a vendor's window (ui_vendor.gd)
const CRAFT := 334274                         # Crafting_All: the shell of a craftsman's window (ui_vendor.gd)
const TEXTS := 4277                           # the string list Stash
const BANK_TEXTS := 310830                    # the string list ClanBank ("ChestNumber")
const HIGHLIGHT_STYLE := 585031               # SelectionRectangleInset (stash_item's highlight)
const TAB_TEMPLATE := "Template_StashShared_Tab"
const FILTER_HOST := "Filter_Buttons"
const ICON_BUTTON := "Template_SharedStash_TabIconBtn"   # a picture's button in the window that names a tab

var storage
var items
var inventory
var vendors
var hero := {}
var dlg: UiDialog                             # the owner's: pictures, plates, fonts
var host                                      # ui_vendor.gd: the tooltip

var filter := {"types": {}, "rarities": {}, "modifiers": {}, "text": ""}
var buying := false                           # the page that buys a tab is shown

var _root: Control
var _panel: Control
var _wrapper: Control
var _tabs_row: Control
var _title_text: Label
var _edit_button: Button
var _bag: Control
var _cells: Array = []
var _buy_page: Control
var _buy_text: Label
var _buy_button: Button
var _filter_buttons: Array = []               # [{button, group, value}]
var _clear: Button
var _search: LineEdit
var _edit_box: Control
var _edit_name: LineEdit
var _edit_icons: Array = []                   # the pictures' buttons of the window that names a tab
var _edit_icon := 0
var _icons := {}
var _highlight: StyleBox
var _styles := {}                             # "id:name" -> the control's fields
var _label_hashes := {}
var _missing := {}


# ---- the records ----
# Read as they are (record_json), since the pictures of a button (tIcon) and a check box's states
# are not in what the native module hands over. read_ahead is for the worker.

static func record(st, id: int) -> Dictionary:
	return UiDialog.raw_record(st, id)        # one copy for every window


# The controls the window reads (_s), for reading ahead.
const USED := [[DIALOG, "Edit_Button"], [DIALOG, "Sort_Stash"], [DIALOG, "StashBackground"], [DIALOG, "StashContainer"], [DIALOG, "Stash_Bag"], [DIALOG, "Stash_ChestTitle_Edit"],
	[DIALOG, "Stash_EditTabs_ChestName"], [DIALOG, "Stash_EditTabs_Overlay"], [DIALOG, "Stash_EditTabs_Overlay_BG"], [DIALOG, "Stash_EditTabs_Overlay_Frame"], [DIALOG, "Stash_Filter"],
	[DIALOG, "Stash_Tab_Purchase"], [DIALOG, "Stash_Tabs_Container"], [DIALOG, "Stash_TextContainer"], [DIALOG, "Stash_Title_BG"], [DIALOG, "Stash_tab_1"], [DIALOG, "Tabs_Divider"],
	[DIALOG, "Title"], [DIALOG, "Title_DecoLeft"], [DIALOG, "Title_DecoRight"], [DIALOG, "framing"], [DIALOG, "stash_tabs"], [DIALOG, "stash_wrapper"],
	[DIALOG, "Stash_EditTabs_Confirm"], [DIALOG, "Stash_EditTabs_Close"],
	[SHARED, "ClearFilters_Container"], [SHARED, "Content"], [SHARED, "FilterQualifiedCount"], [SHARED, "Filter_Clear_Btn"], [SHARED, "PurchaseBtn"], [SHARED, "PurchaseText"],
	[SHARED, "SearchDialog_MagnifyingGlass"], [SHARED, "Template_StashShared_Filter"], [SHARED, "Template_StashShared_Filter_Stack"], [SHARED, "Template_StashShared_TitleBanner"],
	[SHARED, "TextFilter"], [SHARED, "ListTitle_Decor_Left"], [SHARED, "ListTitle_Decor_Right"], [SHARED, FILTER_HOST], [SHARED, ICON_BUTTON],
	[WINDOWS, "BannerTemplate_ListTitle_Full"], [WINDOWS, "BannerTemplate_ListTitle_Full_Stack"], [WINDOWS, "ClosePanel"], [WINDOWS, "ListTitle_Icon_Bullet"], [WINDOWS, "ListTitle_Text"],
	[WINDOWS, "FramingTopFiligree"], [WINDOWS, "FramingBottomFiligree"],
	# the shells of the vendors' and the craftsmen's windows (ui_vendor.gd _make_shell)
	[SHOP, "ShopContainer"], [SHOP, "Shop_Items"], [SHOP, "VendorLeft"], [SHOP, "Shop_scroll"], [SHOP, "Shop_BackgroundArt"], [SHOP, "Shop_Buyback"], [SHOP, "BuybackDivider"],
	[SHOP, "CurrenciesContainer"], [SHOP, "Framing"], [SHOP, "buybackBag"],
	[WINDOWS, "LeftDetails_Template"], [WINDOWS, "LeftDetails_MainContainer"], [WINDOWS, "LeftDetails_TopDeco"], [WINDOWS, "LeftDetails_ExtraContent"], [WINDOWS, "LeftDetails_BottomDeco"],
	[WINDOWS, "LeftDetails_Type_Label"], [WINDOWS, "LeftDetails_InfoDivider"], [WINDOWS, "LeftDetails_Type_Text"], [WINDOWS, "ExtraContentStack"],
	[WINDOWS, "ListTitle_Decor_Left"], [WINDOWS, "ListTitle_Decor_Right"], [WINDOWS, "BottomDeco_CircleContainer"], [WINDOWS, "CircleContainer_Icon"],
	# the question with two buttons (ask)
	[MODALS, "Layout_Stack"], [MODALS, "Title"], [MODALS, "Message"], [MODALS, "TextStack"], [MODALS, "BodyContainer"], [MODALS, "ButtonContainer"], [MODALS, "ButtonStack"],
	[MODALS, "OkButton"], [MODALS, "Cancel"],
	[CRAFT, "CraftingContainers"], [CRAFT, "Crafting_wrapper"], [CRAFT, "Crafter_Nav_tabs"], [CRAFT, "Header_Title"], [CRAFT, "Crafting_Title_MetalAccent_Left"],
	[CRAFT, "Crafting_Title_MetalAccent_Right"], [CRAFT, "CraftingLeft_HeaderDivider"], [CRAFT, "Crafter_Left_Content"], [CRAFT, "Nav_Tabs_BG"], [CRAFT, "Nav_Tabs_StackPanel"],
	[CRAFT, "CrafterTab_Template"], [CRAFT, "Nav_Tabs_Container"], [CRAFT, "Nav_TabDivider"], [CRAFT, "Crafter_Main_Content"], [CRAFT, "CrafterContentContainer"],
	[CRAFT, "MaterialsSection_Template"], [CRAFT, "Crafting_CurrenciesContainer"], [CRAFT, "Crafting_framing"]]

# What was read ahead: the controls' fields, the tiled styles, the sheets of pictures as images
# and the plates of buttons cut and scaled (all plain data: made on the worker's thread, turned
# into textures on the main one when the window is made).
static var _ahead := {"step": 0, "done": false, "styles": {}, "handles": {}, "tiled": {}, "tiled_data": {}, "textures": [], "images": {}, "boxes": {}, "fonts": {}, "font_ids": {1300: true, 1302: true},
	"more": null, "more_done": false, "lists": {}, "texts": {}, "seen": {}}


static func _note(f: Dictionary) -> void:
	for k in f:
		var v = f[k]
		if not (v is float or v is int) or int(v) <= 0:
			continue
		if String(k).begins_with("h") and String(k).contains("Image"):
			_ahead.handles[int(v)] = true
		elif String(k).contains("Tiled"):
			_ahead.tiled[int(v)] = true
		elif String(k) == "snoFont":
			_ahead.font_ids[int(v)] = true
	for k in f:
		var v = f[k]
		if v is Array and (v as Array).size() == 2 and String(k).contains("Text") and int(v[0]) > 0:
			_ahead.lists[int(v[0])] = true


## Reads ahead what the window's first showing needs, a part per call until `budget_usec` is
## used up (-1: all at once); true when done. No node is touched: for the worker's thread.
## `p_ui`: the SwUi with its frames built (without it only the records are read).
static func read_ahead(st, p_ui = null, budget_usec := -1) -> bool:
	if bool(_ahead.done):
		return true
	var t0 := Time.get_ticks_usec()
	while not bool(_ahead.done):
		match int(_ahead.step):
			0:
				for id in [DIALOG, SHARED, WINDOWS, BUTTONS, MODALS, CONTROLS, SHOP, CRAFT]:
					record(st, id)
				_ahead.step = 1
			1:
				for e in USED:
					var f := fields_of(st, int(e[0]), raw_control(st, int(e[0]), String(e[1])))
					_ahead.styles["%d:%s" % [int(e[0]), String(e[1])]] = f
					_note(f)
				for ch in raw_control(st, SHARED, FILTER_HOST).get("arChildren", []):
					if ch is Dictionary:
						_note(fields_of(st, SHARED, ch))
						var over := overrides_of(ch)
						for path in over:
							_note(over[path])
				# the string lists the window's texts come from: a list's first text costs most of
				# a second, so each is read here once (the storage keeps it)
				_ahead.lists[TEXTS] = true
				_ahead.lists[BANK_TEXTS] = true
				for list in _ahead.lists:
					_ahead.texts[int(list)] = st.texts(int(list))
				_ahead.tiled[HIGHLIGHT_STYLE] = true
				_ahead.step = 2
				if p_ui == null:
					_ahead.done = true
			2:
				var sheets := {}
				for sno in _ahead.tiled:
					var t: Dictionary = p_ui.tiled_style(st, int(sno))
					_ahead.tiled_data[int(sno)] = t
					for k in t.get("images", {}):
						_ahead.handles[int(t.images[k])] = true
				for h in _ahead.handles:
					var fr: Dictionary = p_ui.frame(int(h))
					if not fr.is_empty():
						sheets[int(fr.texture)] = true
				for h in tab_icons(st, p_ui):                  # the tabs' pictures: their sheet is among the sheets already
					var fr2: Dictionary = p_ui.frame(int(h))
					if not fr2.is_empty():
						sheets[int(fr2.texture)] = true
					break
				_ahead.textures = sheets.keys()
				# the fonts' files (ui_dialog.gd font(): the bytes are read here, the font made on the main thread)
				for fid in _ahead.font_ids:
					_ahead.fonts[int(fid)] = p_ui.font(st, int(fid))
				_ahead.step = 3
			3:
				if (_ahead.textures as Array).is_empty():
					_ahead.step = 4
				else:
					var id := int((_ahead.textures as Array).pop_back())
					var pic: Image = Game.picture(st, id)
					_ahead.seen[id] = true
					if pic != null:
						_ahead.images[id] = pic
			4:
				# a button's plate (an NSlice tiled style), as ui_dialog.gd's tiled_stylebox makes it
				_make_boxes(p_ui)
				_ahead.done = true
		if budget_usec >= 0 and Time.get_ticks_usec() - t0 >= budget_usec:
			break
	return bool(_ahead.done)


# A button's plate (an NSlice tiled style) cut and scaled, as ui_dialog.gd's tiled_stylebox makes
# it, for every tiled style read ahead that has none yet. `st`: to read a sheet again whose image
# has become a texture meanwhile (the craftsmen's panels are read after the first windows' sheets).
static func _make_boxes(p_ui, st = null) -> void:
	var again := {}
	for sno in _ahead.tiled_data:
		var t: Dictionary = _ahead.tiled_data[sno]
		if t.is_empty() or String(t.get("type", "")) != "NSlice" or _ahead.boxes.has(int(sno)):
			continue
		var fr: Dictionary = p_ui.frame(int(t.images.get("hSourceImage", 0)))
		var base = _ahead.images.get(int(fr.get("texture", -1))) if not fr.is_empty() else null
		if base == null and st != null and not fr.is_empty():
			if not again.has(int(fr.texture)):
				again[int(fr.texture)] = Game.picture(st, int(fr.texture))
			base = again[int(fr.texture)]
		if not (base is Image):
			continue
		var uv: Rect2 = fr.uv
		var sz := Vector2((base as Image).get_width(), (base as Image).get_height())
		var plain: Image = base
		if plain.is_compressed():   # a sheet kept in blocks: unpacked to cut the plate out
			plain = plain.duplicate()
			plain.decompress()
		var img: Image = plain.get_region(Rect2i(Rect2(uv.position * sz, uv.size * sz)))
		img.convert(Image.FORMAT_RGBA8)
		var a: Array = t.arrays.get("slices_a", [])
		var bb: Array = t.arrays.get("slices_b", [])
		var w := img.get_width()
		var h := img.get_height()
		var m := [0, 0, 0, 0]
		if a.size() >= 2:
			m[0] = clampi(int(a[0]), 0, w)
			m[2] = clampi(w - int(a[1]), 0, w)
		if bb.size() >= 2:
			m[1] = clampi(int(bb[0]), 0, h)
			m[3] = clampi(h - int(bb[1]), 0, h)
		var scale := float(t.get("scale", 1.0))
		if scale > 0 and scale != 1.0 and w > 0 and h > 0:
			img.resize(maxi(1, int(w * scale)), maxi(1, int(h * scale)), Image.INTERPOLATE_LANCZOS)
			for i in 4:
				m[i] = int(m[i] * scale)
		_ahead.boxes[int(sno)] = {"image": img, "margins": m, "tile": int(t.num.get("fTileHorizontalBorders", 0)) != 0}


## The dialogs of the craftsmen's tab panels (vendors.tab_panels: Crafting_RepairItems,
## Crafting_SalvageItems, ...), read ahead as the window's own: a dialog's record and its
## controls' fields per call, then their tiled styles and texts, then a sheet of pictures per
## call, then the buttons' plates; true when done. For the worker's thread.
## `at`: how far it has come, kept by the caller for other dialogs than those read ahead for all
## craftsmen (the window of one opened before that); `pictures`: more handles to read with them.
static var _all_panels := {}
static func read_panels(st, p_ui, ids: Array, budget_usec := -1, at := _all_panels, pictures := []) -> bool:
	if bool(at.get("done", false)) or p_ui == null:
		return true
	var t0 := Time.get_ticks_usec()
	if not at.has("panels"):
		at["panels"] = ids.duplicate()
		at["sheets"] = null
		for h in pictures:
			_ahead.handles[int(h)] = true
	while true:
		if not (at.panels as Array).is_empty():
			var id := int((at.panels as Array).pop_back())
			var all: Array = []
			var rec := record(st, id)
			for tm in rec.get("tTemplates", []):
				if tm is Dictionary:
					_controls_of(tm, all)
			for c in all:
				var n := String(c.get("szName", ""))
				var key := "%d:%s" % [id, n]
				if n == "" or _ahead.styles.has(key):
					continue
				var f := fields_of(st, id, c)
				_ahead.styles[key] = f
				_note(f)
		elif at.sheets == null:
			var sheets := {}
			for sno in _ahead.tiled:
				if _ahead.tiled_data.has(int(sno)):
					continue
				var t: Dictionary = p_ui.tiled_style(st, int(sno))
				_ahead.tiled_data[int(sno)] = t
				for k in t.get("images", {}):
					_ahead.handles[int(t.images[k])] = true
			for h in _ahead.handles:
				var fr: Dictionary = p_ui.frame(int(h))
				if not fr.is_empty() and not _ahead.images.has(int(fr.texture)) and not _ahead.seen.has(int(fr.texture)):
					sheets[int(fr.texture)] = true
			for list in _ahead.lists:
				if not _ahead.texts.has(int(list)):
					_ahead.texts[int(list)] = st.texts(int(list))
			at.sheets = sheets.keys()
		elif not (at.sheets as Array).is_empty():
			var sheet := int((at.sheets as Array).pop_back())
			var pic: Image = Game.picture(st, sheet)
			_ahead.seen[sheet] = true
			if pic != null:
				_ahead.images[sheet] = pic
		else:
			_make_boxes(p_ui, st)
			at["done"] = true
			return true
		if budget_usec >= 0 and Time.get_ticks_usec() - t0 >= budget_usec:
			return false
	return false


static func _controls_of(c: Dictionary, out: Array) -> void:
	out.append(c)
	for ch in c.get("arChildren", []):
		if ch is Dictionary:
			_controls_of(ch, out)


## The sheets of more pictures (handles), read ahead the same way, one sheet per call past the
## budget; true when done. For the craftsmen's tab pictures (vendors.tab_pictures).
static func read_sheets(st, p_ui, handles: Array, budget_usec := -1) -> bool:
	if bool(_ahead.more_done) or p_ui == null:
		return true
	var t0 := Time.get_ticks_usec()
	if _ahead.more == null:
		var sheets := {}
		for h in handles:
			var fr: Dictionary = p_ui.frame(int(h))
			if not fr.is_empty() and not _ahead.images.has(int(fr.texture)) and not _ahead.seen.has(int(fr.texture)):
				sheets[int(fr.texture)] = true
		_ahead.more = sheets.keys()
	while not (_ahead.more as Array).is_empty():
		var id := int((_ahead.more as Array).pop_back())
		var pic: Image = Game.picture(st, id)
		_ahead.seen[id] = true
		if pic != null:
			_ahead.images[id] = pic
		if budget_usec >= 0 and Time.get_ticks_usec() - t0 >= budget_usec:
			return false
	_ahead.more_done = true
	return true


## What was read ahead becomes a dialog's: the sheets as textures, the fonts, the tiled styles as
## read. A sheet or a font per call once `budget_usec` is used up (-1: all at once), so the play
## spreads it over frames after the warm-up (a sheet takes tens of ms to become a texture);
## true when nothing is left.
static func adopt(d: UiDialog, budget_usec := -1) -> bool:
	var t0 := Time.get_ticks_usec()
	for sno in _ahead.tiled_data:
		if not d._tiled.has(sno):
			d._tiled[sno] = _ahead.tiled_data[sno]
	while not (_ahead.images as Dictionary).is_empty():
		var id = (_ahead.images as Dictionary).keys()[0]
		if UiDialog.sheet_kept(int(id)) == null:
			UiDialog.keep_sheet(int(id), Game.sheet_texture(null, int(id), _ahead.images[id]))
		(_ahead.images as Dictionary).erase(id)
		if budget_usec >= 0 and Time.get_ticks_usec() - t0 >= budget_usec:
			return false
	while not (_ahead.fonts as Dictionary).is_empty():
		var fid = (_ahead.fonts as Dictionary).keys()[0]
		var bytes: PackedByteArray = _ahead.fonts[fid]
		if not d._fonts.has(fid) and not bytes.is_empty():
			var f := FontFile.new()
			f.data = bytes
			d._fonts[fid] = f
		(_ahead.fonts as Dictionary).erase(fid)
		if budget_usec >= 0 and Time.get_ticks_usec() - t0 >= budget_usec:
			return false
	return true


## The sheets read ahead (texture SNO -> true): let go when memory is short and nobody of service
## is near (ui_dialog.gd let_go_sheets), read again by read_again when the hero comes near.
static func sheets() -> Dictionary:
	return _ahead.seen


## On the worker: reads again the sheets of `ids`, a part per call as read_ahead; what is read is
## taken out of `ids`. adopt() makes the textures. True when none is left.
static func read_again(st, ids: Array, budget_usec: int) -> bool:
	var t0 := Time.get_ticks_usec()
	while not ids.is_empty():
		var id := int(ids.pop_back())
		var pic: Image = Game.picture(st, id)
		if pic != null:
			_ahead.images[id] = pic
		else:
			_ahead.seen.erase(id)                 # no picture: not asked for again
		if Time.get_ticks_usec() - t0 >= budget_usec:
			break
	return ids.is_empty()


## Of these sheets the ones not read ahead yet: read_again takes them.
static func not_read(ids: Array) -> Array:
	var out := ids.filter(func(id): return not _ahead.seen.has(int(id)) and not _ahead.images.has(int(id)))
	for id in out:
		_ahead.seen[int(id)] = true
	return out


## Whether the window's own records and styles are read (read_ahead came to its end).
static func own_read() -> bool:
	return bool(_ahead.done)


## Whether anything read ahead still waits to become textures and fonts.
static func to_adopt() -> bool:
	return not (_ahead.images as Dictionary).is_empty() or not (_ahead.fonts as Dictionary).is_empty()


## The pictures a tab can carry, as handles in their sheet's order. The records name no list:
## the window that names a tab is filled by the game's code (Stash_EditTabs_IconList, buttons
## Template_SharedStash_TabIconBtn with the child "ClanIcon_Icon"). Found: the weapons filter's
## own picture (tIcon.hImageFrameIcon 617214741) lies in the sheet 2DUI_ClanBank_TabIcons
## (478564): 81 frames, 27 pictures in three states each (as drawn: plain, bright, grey), the
## chest first. So the sheet is the one that holds that picture, taken when its name is the
## rule's (ours: vendors.stash_tab_icons_sheet); [] when it is not found.
static func tab_icons(st, p_ui) -> Array:
	if _ahead.has("tab_icons"):
		return _ahead.tab_icons
	var out: Array = []
	if p_ui == null:
		return out
	for ch in raw_control(st, SHARED, FILTER_HOST).get("arChildren", []):
		if not (ch is Dictionary):
			continue
		var h := int(fields_of(st, SHARED, ch).get("hImageFrameIcon", 0))
		if h == 0:
			continue
		var fr: Dictionary = p_ui.frame(h)
		if fr.is_empty():
			continue
		var sheet := int(fr.texture)
		if String(st.sno_info(sheet).get("name", "")) != Rules.text("vendors.stash_tab_icons_sheet", "2DUI_ClanBank_TabIcons"):
			continue
		for f in record(st, sheet).get("ptFrame", []):
			if f is Dictionary and int(f.get("hImageHandle", 0)) != 0:
				out.append(int(f.hImageHandle))
		break
	_ahead["tab_icons"] = out
	return out


## A tab's picture: `state` 0 plain, 1 bright (the chosen tab), 2 grey. Null when the sheet is
## not found (the tab's template has its own picture then).
func tab_icon(index: int, state: int) -> Texture2D:
	var all := tab_icons(storage, dlg.ui)
	var per := maxi(1, Rules.whole("vendors.stash_tab_icon_states", 3))   # ours: how the sheet is read
	var at := index * per + clampi(state, 0, per - 1)
	return dlg.image(int(all[at])) if index >= 0 and at < all.size() else null


func tab_icon_count() -> int:
	return tab_icons(storage, dlg.ui).size() / maxi(1, Rules.whole("vendors.stash_tab_icon_states", 3))


func _adopt() -> void:
	adopt(dlg)


## A button's plate of a tiled style, made once: from what was read ahead, else as ui_dialog.gd makes it.
var _boxes := {}
func tiled_box(sno: int) -> StyleBox:
	if sno <= 0:
		return null
	if not _boxes.has(sno):
		var sb: StyleBox = null
		var b = _ahead.boxes.get(sno)
		if b is Dictionary:
			var t := StyleBoxTexture.new()
			t.texture = ImageTexture.create_from_image(b.image)
			t.texture_margin_left = b.margins[0]
			t.texture_margin_top = b.margins[1]
			t.texture_margin_right = b.margins[2]
			t.texture_margin_bottom = b.margins[3]
			t.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT if bool(b.tile) else StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
			sb = t
		else:
			sb = dlg.tiled_stylebox(sno)
		_boxes[sno] = sb
	return _boxes[sno]


# A style's fields laid flat: {field: number | picture handle | record number | [r, g, b, a] |
# [string list, label hash] | [dialog, name hash] (hParentStyle, hTemplate) | text}. The first
# one of a name counts.
static func _flat(o, key: String, out: Dictionary) -> void:
	if o is Dictionary:
		if o.has("data_store") and o.has("value"):
			_flat(o.value, key, out)
		elif o.has("hImageHandle"):
			if int(o.hImageHandle) != 0 and not out.has(key):
				out[key] = int(o.hImageHandle)
		elif o.has("snoStringList") and o.has("szLabel"):
			if o.snoStringList is Dictionary and int(o.szLabel) != 0 and not out.has(key):
				out[key] = [int(o.snoStringList.get("sno", 0)), int(o.szLabel)]
		elif o.has("snoUI") and o.has("szControlName"):
			if int(o.szControlName) != 0 and not out.has(key):
				out[key] = [int(o.snoUI.get("sno", 0)) if o.snoUI is Dictionary else 0, int(o.szControlName)]
		elif o.has("sno") and o.has("name"):
			if not out.has(key):
				out[key] = int(o.sno)
		else:
			for k in o:
				if not String(k).begins_with("tOn"):
					_flat(o[k], String(k), out)
	elif o is Array:
		var plain := not (o as Array).is_empty()
		for v in o:
			if not (v is float or v is int):
				plain = false
		if plain:
			if not out.has(key):
				out[key] = o
		else:
			for v in o:
				_flat(v, key, out)
	elif o is float or o is int:
		if not out.has(key):
			out[key] = o
	elif o is String and o != "" and not out.has(key):
		out[key] = o


static func _find(c, n: String) -> Dictionary:
	if not (c is Dictionary):
		return {}
	if String(c.get("szName", "")) == n:
		return c
	for ch in c.get("arChildren", []):
		var r := _find(ch, n)
		if not r.is_empty():
			return r
	return {}


# A control of a dialog's record by its name (the root's tree, then the templates').
static func raw_control(st, id: int, n: String) -> Dictionary:
	var rec := record(st, id)
	var r := _find(rec.get("tUIRoot"), n)
	if r.is_empty():
		for t in rec.get("tTemplates", []):
			r = _find(t, n)
			if not r.is_empty():
				break
	return r


# A named style of a dialog (ptStyles) by the hash of its name.
static func named_style(st, id: int, h: int) -> Dictionary:
	var out := {}
	for s in record(st, id).get("ptStyles", []):
		if s is Dictionary and int(s.get("nKey", 0)) == h:
			_flat(s.get("ptStyle", []), "", out)
			break
	return out


# What an instance of a template changes in the template's children (ptTemplateInstanceConfig.
# tStyleOverrides): {the child's path: its fields}. The kinds' filter boxes carry their picture
# so (the child "FilterSelection": hImageFrame).
static func overrides_of(c: Dictionary) -> Dictionary:
	var out := {}
	var cfgs = c.get("ptTemplateInstanceConfig")
	if not (cfgs is Array):
		return out
	for cfg in cfgs:
		if not (cfg is Dictionary) or not (cfg.get("tStyleOverrides") is Array):
			continue
		for o in cfg.tStyleOverrides:
			if o is Dictionary:
				var f := {}
				_flat(o.get("tStyle", []), "", f)
				out[String(o.get("szPathToControl", ""))] = f
	return out


# The fields a control ends up with: its own, then its parent styles' (hParentStyle, up to four
# deep), then those of the template it instances (hTemplate) with that one's parents.
static func fields_of(st, id: int, c: Dictionary) -> Dictionary:
	var out := {}
	_flat(c.get("ptInlineStyle", []), "", out)
	_add_parents(st, id, out, out)
	var t = out.get("hTemplate")
	if t is Array:
		var tid := int(t[0]) if int(t[0]) > 0 else id
		for tm in record(st, tid).get("tTemplates", []):
			if tm is Dictionary and UiDialog.name_hash(String(tm.get("szName", ""))) == int(t[1]):
				var tf := {}
				_flat(tm.get("ptInlineStyle", []), "", tf)
				_add_parents(st, tid, tf, tf)
				for k in tf:
					if not out.has(k):
						out[k] = tf[k]
				break
	return out


static func _add_parents(st, id: int, from: Dictionary, out: Dictionary) -> void:
	var home := id
	for depth in 4:
		var p = from.get("hParentStyle")
		if not (p is Array):
			return
		var pid := int(p[0]) if int(p[0]) > 0 else home
		var ps := named_style(st, pid, int(p[1]))
		if ps.is_empty():
			return
		for k in ps:
			if not out.has(k) and k != "hParentStyle":
				out[k] = ps[k]
		from = ps
		home = pid


# The fields of the control `n` of dialog `id` (kept).
func _s(id: int, n: String) -> Dictionary:
	var key := "%d:%s" % [id, n]
	if not _styles.has(key):
		_styles[key] = _ahead.styles[key] if _ahead.styles.has(key) else fields_of(storage, id, raw_control(storage, id, n))
	return _styles[key]


func _num(s: Dictionary, k: String, def: float) -> float:
	var v = s.get(k)
	return float(v) if (v is float or v is int) else def


func _color(s: Dictionary, k: String, def: Color) -> Color:
	var v = s.get(k)
	if v is Array and (v as Array).size() >= 3:
		return Color(float(v[0]) / 255.0, float(v[1]) / 255.0, float(v[2]) / 255.0, float(v[3]) / 255.0 if v.size() > 3 else 1.0)
	return def


func _img(s: Dictionary, k: String) -> Texture2D:
	var h := int(_num(s, k, 0))
	if h == 0:
		return null
	var tex := dlg.image(h)
	if tex == null and not _missing.has(h):
		_missing[h] = true
		print("stash: no picture for %s %d" % [k, h])
	return tex


# A text of a string list by the hash of its label (ui_inventory.gd does the same).
func _text_by_hash(ref, values := {}) -> String:
	if not (ref is Array) or (ref as Array).size() < 2 or int(ref[0]) <= 0:
		return ""
	var list := int(ref[0])
	if not _label_hashes.has(list):
		var by_hash := {}
		var all = _ahead.texts[list] if _ahead.texts.has(list) else storage.texts(list)
		if all is Dictionary:
			for label in all:
				by_hash[UiDialog.name_hash(String(label))] = String(label)
		_label_hashes[list] = by_hash
	var label := String((_label_hashes[list] as Dictionary).get(int(ref[1]), ""))
	return GameText.plain(_raw_text(list, label), {"values": values} if not values.is_empty() else {}) if label != "" else ""


# A text as the game writes it: from the lists read ahead, else from the storage.
func _raw_text(list: int, label: String) -> String:
	if _ahead.texts.has(list) and (_ahead.texts[list] is Dictionary) and (_ahead.texts[list] as Dictionary).has(label):
		return String(_ahead.texts[list][label])
	return String(storage.text(list, label))


func _t(label: String, values := {}) -> String:
	return GameText.plain(_raw_text(TEXTS, label), {"values": values})


# ---- the parts ----

# A cell of the grid.
class Cell extends Control:
	var screen
	var index := -1
	var back: Panel
	var icon: TextureRect
	var count: Label
	var over: Panel

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		back = Panel.new()
		icon = TextureRect.new()
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		count = Label.new()
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		count.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		over = Panel.new()
		over.visible = false
		for c in [back, icon, count, over]:
			(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
			(c as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			add_child(c)

	func _notification(what: int) -> void:
		if screen == null:
			return
		if what == NOTIFICATION_MOUSE_ENTER:
			screen._hovered(self)
		elif what == NOTIFICATION_MOUSE_EXIT:
			screen._unhovered(self)

	func _gui_input(e: InputEvent) -> void:
		var mb := e as InputEventMouseButton
		if screen != null and mb != null and mb.pressed:
			if mb.button_index == MOUSE_BUTTON_RIGHT or (mb.button_index == MOUSE_BUTTON_LEFT and mb.double_click):
				screen._take(index)
				accept_event()

	func _get_drag_data(_at: Vector2) -> Variant:
		if screen == null or screen.thing(index).is_empty():
			return null
		var p := TextureRect.new()
		p.texture = icon.texture
		p.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		p.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		p.size = get_global_rect().size
		p.modulate.a = 0.85
		set_drag_preview(p)
		screen._unhovered(self)
		return {"stash_cell": {"tab": int(screen.vendors.stash_tab), "index": index}}

	func _can_drop_data(_at: Vector2, data: Variant) -> bool:
		return screen != null and screen.can_drop(data)

	func _drop_data(_at: Vector2, data: Variant) -> void:
		if screen != null:
			screen.drop(data, -1, index)


# The window's ground and a tab: they take what is dragged onto them.
class DropArea extends Control:
	var screen
	var tab := -1                             # a tab's button: its tab

	func _can_drop_data(_at: Vector2, data: Variant) -> bool:
		return screen != null and screen.can_drop(data)

	func _drop_data(_at: Vector2, data: Variant) -> void:
		if screen != null:
			screen.drop(data, tab, -1)


func setup(p_storage, p_items, p_inventory, p_vendors, p_hero: Dictionary, p_dlg: UiDialog, p_host) -> void:
	storage = p_storage
	items = p_items
	inventory = p_inventory
	vendors = p_vendors
	hero = p_hero
	dlg = p_dlg
	host = p_host
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	resized.connect(_scale)


func _scale() -> void:
	if _root == null:
		return
	var k := size.y / UiDialog.DESIGN.y if size.y > 0 else 1.0
	_root.scale = Vector2(k, k)
	_root.size = Vector2(size.x / k, UiDialog.DESIGN.y)


func _font(id: int) -> Font:
	return dlg.font(id)


func _label(font_id: int, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var f := _font(font_id)
	if f != null:
		l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


# A plate (a tiled style) filling `parent`, behind what else it holds; false when it has none.
func _plate(parent: Control, tiled: int, alpha := 1.0) -> bool:
	if tiled <= 0:
		return false
	var p: Control = _side_pieces(tiled)
	if p == null:
		p = dlg._tiled_piece(tiled)
	if p == null:
		return false
	p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	p.modulate.a = alpha
	parent.add_child(p)
	parent.move_child(p, 0)
	return true


# A tiled style of three pieces side by side (HorizontalTiledWindowPieces: hPieceLeft,
# hPieceMiddle, hPieceRight at flImageScale): the ends keep their width, the middle fills what
# is between, all as tall as the holder. The panel's frame is one (PanelFrame 600374: two ends
# 476 x 2185 with the side bars and the corners, the middle 199 wide with the top and bottom
# bars; at 0.5 they make the 1070 the template asks for). Null for other kinds.
func _side_pieces(tiled: int) -> Control:
	if not dlg._tiled.has(tiled):
		dlg._tiled[tiled] = dlg.ui.tiled_style(storage, tiled)
	var t: Dictionary = dlg._tiled[tiled]
	if t.is_empty() or String(t.get("type", "")) != "HorizontalTiledWindowPieces":
		return null
	var im: Dictionary = t.get("images", {})
	var texs := [dlg.image(int(im.get("hPieceLeft", 0))), dlg.image(int(im.get("hPieceMiddle", 0))), dlg.image(int(im.get("hPieceRight", 0)))]
	if texs[1] == null or (texs[0] == null and texs[2] == null):
		return null
	var k := float(t.get("scale", 1.0))
	if k <= 0.0:
		k = 1.0
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var parts: Array = []
	for tex in texs:
		var tr: TextureRect = null
		if tex != null:
			tr = TextureRect.new()
			tr.texture = tex
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_SCALE
			tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			holder.add_child(tr)
		parts.append(tr)
	holder.resized.connect(func():
		var lw: float = (texs[0] as Texture2D).get_width() * k if texs[0] != null else 0.0
		var rw: float = (texs[2] as Texture2D).get_width() * k if texs[2] != null else 0.0
		if lw + rw > holder.size.x and lw + rw > 0.0:     # narrower than its two ends: they share the width
			var q := holder.size.x / (lw + rw)
			lw *= q
			rw *= q
		if parts[0] != null:
			(parts[0] as Control).position = Vector2.ZERO
			(parts[0] as Control).size = Vector2(lw, holder.size.y)
		(parts[1] as Control).position = Vector2(lw, 0)
		(parts[1] as Control).size = Vector2(maxf(0.0, holder.size.x - lw - rw), holder.size.y)
		if parts[2] != null:
			(parts[2] as Control).position = Vector2(holder.size.x - rw, 0)
			(parts[2] as Control).size = Vector2(rw, holder.size.y))
	return holder


func _picture(parent: Control, tex: Texture2D, at: Rect2) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.position = at.position
	tr.size = at.size
	parent.add_child(tr)
	return tr


func _box(parent: Control, at: Rect2) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.position = at.position
	c.size = at.size
	parent.add_child(c)
	return c


# A button's plates by state: tiled styles (keys in `tiled`) or pictures (keys in `pics`), each
# [normal, hover, pressed, disabled]. The plates ask for no size of their own.
func _dress(b: Button, s: Dictionary, tiled: Array, pics: Array) -> void:
	_sounds(b, s)
	var states := ["normal", "hover", "pressed", "disabled"]
	for i in states.size():
		var sb: StyleBox = null
		if i < tiled.size() and int(_num(s, String(tiled[i]), 0)) > 0:
			sb = tiled_box(int(_num(s, String(tiled[i]), 0)))
		if sb == null and i < pics.size():
			var tex := _img(s, String(pics[i]))
			if tex != null:
				var t := StyleBoxTexture.new()
				t.texture = tex
				sb = t
		if sb == null:
			continue
		sb = sb.duplicate()
		sb.set_content_margin_all(0.0)
		b.add_theme_stylebox_override(states[i], sb)
		if i == 0:
			b.add_theme_stylebox_override("focus", sb)
		elif i == 2:
			b.add_theme_stylebox_override("hover_pressed", sb)


# A button's sounds from the same style as its plates, laid flat with its parents' and its
# template's: snoMouseOverSound, snoClickSound; a check box ticked and cleared:
# snoSelectedCheckBoxSound, snoDeselectedCheckBoxSound in the click's place (as ui_sound.gd does);
# a radio button that becomes the chosen one: snoOnSelectedSound besides the click (HYPOTHESIS by
# the field's name; `chosen` says whether it was the chosen one already). A field the records do
# not give stays silent. Once a button; tied before the button's own work, which may free it.
# Under the rule "vendors.button_sounds".
var _pressed_at := Rect2()                    # where a button was pressed, till the mouse leaves it
var _pressed_frame := 0

func _sounds(b: Button, s: Dictionary, chosen := Callable()) -> void:
	if b.has_meta("sounds"):
		return
	b.set_meta("sounds", true)
	var over := int(_num(s, "snoMouseOverSound", 0))
	var click := int(_num(s, "snoClickSound", 0))
	var ticked := int(_num(s, "snoSelectedCheckBoxSound", 0))
	var cleared := int(_num(s, "snoDeselectedCheckBoxSound", 0))
	var select := int(_num(s, "snoOnSelectedSound", 0))
	if Rules.flag("vendors.button_sounds", true):
		for sound in [over, click, ticked, cleared, select]:
			UiSound.prepare(storage, sound, "a button of the shop's or the chest's window")
	b.mouse_entered.connect(func():
		# ours: a press may build the buttons anew under a mouse that stays; the new one at the
		# same place is not entered a second time
		var again := _pressed_at.has_area() and _pressed_at.is_equal_approx(b.get_global_rect())
		_pressed_at = Rect2()
		if not again:
			_sound("over", over))
	b.mouse_exited.connect(func():
		if Engine.get_process_frames() > _pressed_frame + 1:
			_pressed_at = Rect2())
	b.pressed.connect(func():
		_pressed_at = b.get_global_rect()
		_pressed_frame = Engine.get_process_frames()
		var tick := (ticked if b.button_pressed else cleared) if b.toggle_mode else 0
		if tick > 0:
			_sound("check" if b.button_pressed else "uncheck", tick)
			return
		_sound("click", click)
		if select > 0 and not (chosen.is_valid() and bool(chosen.call())):
			_sound("select", select))


func _sound(kind: String, sound: int) -> void:
	if sound <= 0 or not Rules.flag("vendors.button_sounds", true):
		return
	button_sounded.emit(kind, sound)
	UiSound.play_sound(storage, sound, "%s of a button of the shop's or the chest's window" % kind)


func _text_button(s: Dictionary, text: String) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.text = text
	var f := _font(int(_num(s, "snoFont", 1300)))
	if f != null:
		b.add_theme_font_override("font", f)
	b.add_theme_font_size_override("font_size", int(_num(s, "dwFontSize", 18)))
	b.add_theme_color_override("font_color", _color(s, "rgbaForeground", Color(0.89, 0.86, 0.82)))
	b.add_theme_color_override("font_hover_color", _color(s, "rgbaForegroundHighlight", Color(0.97, 0.95, 0.92)))
	b.add_theme_color_override("font_pressed_color", _color(s, "rgbaForegroundPushed", Color(0.57, 0.55, 0.51)))
	b.add_theme_color_override("font_disabled_color", _color(s, "rgbaForegroundDisabled", Color(0.35, 0.35, 0.35)))
	_dress(b, s, ["snoBtnTiledStyleNormal", "snoBtnTiledStyleMouseOver", "snoBtnTiledStylePressed", "snoBtnTiledStyleDisabled"], [])
	return b


func _text_width(b: Button) -> float:
	var f := b.get_theme_font("font")
	return f.get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, b.get_theme_font_size("font_size")).x if f != null else 100.0


# ---- the game's question with two buttons ----
#
# ModalNotifications_Default: Layout_Stack (750 wide, its plate) in the middle of the screen
# holds the Title on its plate (Modal_Header), the BodyContainer with the Message (TextStack's
# nTop and margins, the Message's nWidth and nMinHeight) and the ButtonContainer on its plate
# (Modal_Footer) with OkButton and Cancel side by side (ButtonStack's spacing and margins).
# The window eats the clicks of what stands under it. NOT DRAWN: ModalFraming, the title's
# two ornaments, the storyboard of the opening. Ours: a button's height when its style names
# none (48), the title's height as its font's with the record's flTextInsetY over and under.
var _asking: Control = null

## Asks in `root` (a control in design pixels); `on_yes` is called when the first button is
## pressed. One question at a time: a new one takes the old one's place.
func ask(root: Control, title: String, message: String, on_yes: Callable) -> Control:
	stop_asking()
	var veil := Control.new()
	veil.name = "Modal"
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	veil.size = Vector2(root.size.x, UiDialog.DESIGN.y)
	root.add_child(veil)
	_asking = veil
	var ls := _s(MODALS, "Layout_Stack")
	var w := _num(ls, "nWidth", 750.0)
	var ts := _s(MODALS, "Title")
	var tl := _label(int(_num(ts, "snoFont", 1300)), int(_num(ts, "dwFontSize", 24)), _color(ts, "rgbaForeground", Color.BLACK))
	tl.text = title
	tl.uppercase = _num(ts, "bTextAllCaps", 0) != 0
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var th: float = tl.get_minimum_size().y + 2.0 * _num(ts, "flTextInsetY", 10.0)
	var ms := _s(MODALS, "Message")
	var ml := _label(int(_num(ms, "snoFont", 1300)), int(_num(ms, "dwFontSize", 20)), _color(ms, "rgbaForeground", Color(0.89, 0.86, 0.82)))
	ml.text = message
	ml.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ml.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ml.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var mw := _num(ms, "nWidth", 452.0)
	var mf := ml.get_theme_font("font")
	var mh := maxf(_num(ms, "nMinHeight", 120.0), mf.get_multiline_string_size(message, HORIZONTAL_ALIGNMENT_CENTER, mw, ml.get_theme_font_size("font_size")).y if mf != null else 0.0)
	var st := _s(MODALS, "TextStack")
	var top := _num(st, "nTop", 12.0) + _num(st, "flTop", 24.0)
	var bh := top + mh + _num(st, "flBottom", 24.0)
	var bs := _s(MODALS, "ButtonStack")
	var oks := _s(MODALS, "OkButton")
	var nos := _s(MODALS, "Cancel")
	var bw := _num(oks, "nWidth", _num(nos, "nWidth", 200.0))
	var bth := _num(oks, "nHeight", _num(oks, "nMinHeight", 48.0))
	var gap := _num(bs, "nStackSpacing", 15.0)
	var fh := _num(bs, "flTop", 11.0) + bth + _num(bs, "flBottom", 8.0)
	var at := Vector2((veil.size.x - w) * 0.5, (veil.size.y - th - bh - fh) * 0.5)
	var box := _box(veil, Rect2(at, Vector2(w, th + bh + fh)))
	var ground := _box(box, Rect2(Vector2.ZERO, Vector2(w, th + bh + fh)))
	ground.clip_contents = true                          # a plate's tile is larger than the window
	_plate(ground, int(_num(ls, "snoTiledStyle", 787949)))
	var body := _box(box, Rect2(0, th, w, bh))
	body.clip_contents = true
	_plate(body, int(_num(_s(MODALS, "BodyContainer"), "snoTiledStyle", 601764)))
	ml.position = Vector2((w - mw) * 0.5, top)
	ml.size = Vector2(mw, mh)
	body.add_child(ml)
	var head := _box(box, Rect2(_num(ts, "nLeft", -7.0), 0, w - _num(ts, "nLeft", -7.0) - _num(ts, "nRight", -6.0), th))
	_plate(head, int(_num(ts, "snoTiledStyle", 958521)))
	tl.size = head.size
	head.add_child(tl)
	var fc := _s(MODALS, "ButtonContainer")
	var foot := _box(box, Rect2(_num(fc, "nLeft", -1.0), th + bh, w - _num(fc, "nLeft", -1.0) - _num(fc, "nRight", -1.0), fh))
	foot.clip_contents = true
	_plate(foot, int(_num(fc, "snoTiledStyle", 601721)))
	var x := (foot.size.x - 2.0 * bw - gap) * 0.5
	for e in [[oks, on_yes], [nos, Callable()]]:
		var b := _text_button(e[0], _text_by_hash((e[0] as Dictionary).get("hText")))
		b.name = "Yes" if (e[1] as Callable).is_valid() else "No"
		b.position = Vector2(x, _num(bs, "flTop", 11.0))
		b.size = Vector2(bw, bth)
		b.clip_text = true
		b.pressed.connect(_answered.bind(e[1]))
		foot.add_child(b)
		x += bw + gap
	return veil


func asking() -> Control:
	return _asking if _asking != null and is_instance_valid(_asking) else null


func stop_asking() -> void:
	var a := asking()
	_asking = null
	if a != null:
		a.get_parent().remove_child(a)
		a.queue_free()


func _answered(then: Callable) -> void:
	stop_asking()
	if then.is_valid():
		then.call()


# For finding what the first showing waits for: the parts that took 50 ms or more.
var _clock := 0
var _slow: PackedStringArray = []
func _lap(what: String) -> void:
	var now := Time.get_ticks_msec()
	if now - _clock >= 50:
		_slow.append("%s %d ms" % [what, now - _clock])
	_clock = now


func _make() -> void:
	var started := Time.get_ticks_msec()
	_clock = started
	read_ahead(storage)                                  # the records at the least (all of it in play: the worker's)
	_adopt()
	ItemPlate.warm(dlg)
	_lap("the records and the sheets of pictures")
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	var design := UiDialog.DESIGN
	# StashContainer: PanelStyle_Container's width, at the left; nTop / nBottom its own
	var cs := _s(DIALOG, "StashContainer")
	var top := _num(cs, "nTop", 80.0)
	var area := DropArea.new()
	area.screen = self
	area.mouse_filter = Control.MOUSE_FILTER_STOP
	area.position = Vector2(0, top)
	area.size = Vector2(_num(cs, "nWidth", 780.0), design.y - top - _num(cs, "nBottom", 65.0))
	area.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and _search != null and _search.has_focus():
			_search.release_focus())
	_panel = area
	_root.add_child(_panel)
	# StashBackground: the plate HellGothicChill, nLeft / nRight 18
	var bs := _s(DIALOG, "StashBackground")
	var ground := _box(_panel, Rect2(_num(bs, "nLeft", 18.0), 0, _panel.size.x - _num(bs, "nLeft", 18.0) - _num(bs, "nRight", 18.0), _panel.size.y))
	if not _plate(ground, int(_num(bs, "snoTiledStyle", 787949))):
		var flat := ColorRect.new()                        # ours, when the plate cannot be drawn
		flat.color = Color(0.05, 0.045, 0.04, 0.96)
		flat.mouse_filter = Control.MOUSE_FILTER_IGNORE
		flat.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		ground.add_child(flat)
	# framing: PanelTemplate_Framing (nWidth 830 about the panel's middle), the instance's nTop -22, nBottom -12
	var fs := _s(DIALOG, "framing")
	var fw := _num(fs, "nWidth", 830.0)
	var frame := _box(_panel, Rect2((_panel.size.x - fw) * 0.5, _num(fs, "nTop", -22.0), fw, _panel.size.y - _num(fs, "nTop", -22.0) - _num(fs, "nBottom", -12.0)))
	_plate(frame, int(_num(fs, "snoTiledStyle", 600374)))
	for deco in ["FramingTopFiligree", "FramingBottomFiligree"]:
		var ds := _s(WINDOWS, deco)
		var tex := _img(ds, "hImageFrame")
		if tex != null:
			var dw := _num(ds, "nWidth", 400.0)
			var dh := _num(ds, "nHeight", 47.0)
			var dy := _num(ds, "nTop", 3.0) if int(_num(ds, "eVerticalAnchoring", 0)) == 0 else frame.size.y - dh - _num(ds, "nBottom", 4.0)
			_picture(frame, tex, Rect2((fw - dw) * 0.5, dy, dw, dh))
	_lap("the ground and the frame")
	_make_title()
	_lap("the title")
	# stash_wrapper: PanelStyle_Content's nLeft / nRight 23, its own nTop 67 and nHeight 970
	var ws := _s(DIALOG, "stash_wrapper")
	var wl := _num(ws, "nLeft", 23.0)
	_wrapper = _box(_panel, Rect2(wl, _num(ws, "nTop", 67.0), _panel.size.x - wl - _num(ws, "nRight", 23.0), _num(ws, "nHeight", 970.0)))
	var ts := _s(DIALOG, "Stash_Tabs_Container")
	var tab := _s(DIALOG, "Stash_tab_1")
	_tabs_row = _box(_wrapper, Rect2(0, _num(ts, "nTop", 14.0), _wrapper.size.x, _num(tab, "nHeight", 60.0)))
	# Tabs_Divider: PanelStyle_TabDivider's picture under the row (nHeight 22, nWidth 700, nBottom -12)
	var dv := _s(DIALOG, "Tabs_Divider")
	var dvt := _img(dv, "hImageFrame")
	if dvt != null:
		var dww := _num(dv, "nWidth", 700.0)
		_picture(_wrapper, dvt, Rect2((_wrapper.size.x - dww) * 0.5, _tabs_row.position.y + _tabs_row.size.y - _num(dv, "nHeight", 22.0) - _num(dv, "nBottom", -12.0), dww, _num(dv, "nHeight", 22.0)))
	_make_title_row()
	_lap("the chest's name row")
	_make_bag()
	_lap("the grid")
	_make_filters()
	_lap("the filters")
	_make_close(frame)
	_panel.move_child(frame, -1)                        # the frame lies over the parts, as in the record
	_make_edit()
	_highlight = tiled_box(HIGHLIGHT_STYLE)
	if _highlight == null:
		var hl := StyleBoxFlat.new()
		hl.bg_color = Color(1, 1, 1, 0.06)
		hl.border_color = Color(0.9, 0.8, 0.55)
		hl.set_border_width_all(2)
		_highlight = hl
	_scale()
	_lap("the closing button, the naming window, the highlight")
	if Time.get_ticks_msec() - started >= 50:
		print("stash: the window made in %d ms (%s); pictures not found so far: %d" % [Time.get_ticks_msec() - started, ", ".join(_slow), dlg.missing_images])


# Title: ModalHeader (the plate Modal_Header, ExocetMedium 30, capitals, the text's inset 40 x 10).
func _make_title() -> void:
	var s := _s(DIALOG, "Title")
	var fsz := int(_num(s, "dwFontSize", 30))
	var h := fsz + 2.0 * _num(s, "flTextInsetY", 10.0) + 6.0
	var l := _num(s, "nLeft", 20.0)
	var box := _box(_panel, Rect2(l, 0, _panel.size.x - l - _num(s, "nRight", 20.0), h))
	_lap("title: fields")
	_plate(box, int(_num(s, "snoTiledStyle", 958521)))
	_lap("title: plate")
	var t := _label(int(_num(s, "snoFont", 174866)), fsz, _color(s, "rgbaForeground", Color.BLACK))
	_lap("title: font")
	t.text = _text_by_hash(s.get("hText"))
	_lap("title: text")
	if t.text == "":
		t.text = _t("StashTitle")
	t.uppercase = _num(s, "bTextAllCaps", 1) != 0
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# the capitals stand in the plate's middle (seen in the game's window). A Label centres the
	# whole line, and this font's line reaches far under its capitals, which lifted them into
	# the frame's thorns; so the line is put by its base line. Ours: the capitals' height as a
	# share of the font's size.
	var tf := _font(int(_num(s, "snoFont", 174866)))
	if tf != null:
		var asc := tf.get_ascent(fsz)
		var cap := Rules.num("vendors.stash_title_cap", 0.7) * fsz
		t.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		t.position = Vector2(0, h * 0.5 - asc + cap * 0.5)
		t.size = Vector2(box.size.x, asc + tf.get_descent(fsz))
	else:
		t.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_child(t)
	for side in ["Title_DecoLeft", "Title_DecoRight"]:
		var ds := _s(DIALOG, side)
		var tex := _img(ds, "hImageFrame")
		if tex != null:
			var w := _num(ds, "nWidth", 20.0)
			var x := _num(ds, "nLeft", 35.0) if side == "Title_DecoLeft" else box.size.x - w - _num(ds, "nRight", 35.0)
			_picture(box, tex, Rect2(x, (h - _num(ds, "nHeight", 20.0)) * 0.5, w, _num(ds, "nHeight", 20.0)))


# Stash_Title_BG: the sort button, the chest's name, the button that names the tab.
func _make_title_row() -> void:
	var s := _s(DIALOG, "Stash_Title_BG")
	var l := _num(s, "nLeft", 25.0)
	var h := _num(s, "nHeight", 55.0)
	var row := _box(_wrapper, Rect2(l, _num(s, "nTop", 90.0), _wrapper.size.x - l - _num(s, "nRight", 25.0), h))
	var banner := _s(SHARED, "Template_StashShared_TitleBanner")
	var plate := _box(row, Rect2(0, (h - _num(banner, "nHeight", 50.0)) * 0.5, row.size.x, _num(banner, "nHeight", 50.0)))
	_plate(plate, int(_num(banner, "snoTiledStyle", 513292)))
	for side in ["ListTitle_Decor_Left", "ListTitle_Decor_Right"]:
		var ds := _s(SHARED, side)
		var tex := _img(ds, "hImageFrame")
		if tex != null:
			var w := _num(ds, "nWidth", 22.0)
			_picture(plate, tex, Rect2(0.0 if side.ends_with("Left") else plate.size.x - w, 0, w, plate.size.y - _num(ds, "nBottom", 4.0)))
	var at := _num(_s(DIALOG, "Stash_TextContainer"), "nLeft", 20.0)
	var ss := _s(DIALOG, "Sort_Stash")
	var sort := Button.new()
	sort.focus_mode = Control.FOCUS_NONE
	_dress(sort, ss, [], ["hImageFrame", "hImageFrameMouseOver", "hImageFramePressed", "hImageFrameDisable"])
	# SortBag's pictures are 28 x 32; the instance's box is 56 x 56 (the picture in its middle)
	var pic := Vector2(28, 32)
	var sb := _img(ss, "hImageFrame")
	if sb != null:
		# ours: a sheet's picture with no size of its own in the record is drawn at half its
		# pixels, as the tiled styles of these sheets are (flImageScale 0.5); at its full
		# pixels the button was about twice the game's
		pic = sb.get_size() * Rules.num("vendors.sheet_picture_scale", 0.5)
	sort.position = Vector2(at, (h - pic.y) * 0.5)
	sort.size = pic
	sort.tooltip_text = _text_by_hash(ss.get("hTooltipText")).replace("{s1}", "").strip_edges()
	sort.pressed.connect(func():
		vendors.stash_sort()
		refresh())
	row.add_child(sort)
	var es := _s(DIALOG, "Stash_ChestTitle_Edit")
	_title_text = _label(int(_num(es, "snoFont", 1302)), int(_num(es, "dwFontSize", 21)), _color(es, "rgbaForeground", Color(0.87, 0.85, 0.83)))
	_title_text.uppercase = true                         # as the game's window shows it (the style's bTextAllCaps is not in its fields)
	_title_text.position = Vector2(at + pic.x + 14.0, 0)
	_title_text.size = Vector2(row.size.x * 0.5, h)
	_title_text.clip_text = true
	row.add_child(_title_text)
	var bs := _s(DIALOG, "Edit_Button")
	_edit_button = _text_button(bs, _text_by_hash(bs.get("hText")))
	var bw := _text_width(_edit_button) + 2.0 * _num(bs, "flTextInsetX", 30.0)
	var bh := _num(bs, "nHeight", 38.0)
	_edit_button.size = Vector2(bw, bh)
	_edit_button.position = Vector2(row.size.x - bw - _num(bs, "nRight", 20.0), (h - bh) * 0.5 + _num(bs, "nTop", -2.0))
	_edit_button.pressed.connect(_open_edit)
	row.add_child(_edit_button)


# Stash_Bag and its cells; over it the page that buys a tab.
func _make_bag() -> void:
	var s := _s(DIALOG, "Stash_Bag")
	var w := _num(s, "nWidth", 680.0)
	var h := _num(s, "nHeight", 540.0)
	_bag = _box(_wrapper, Rect2((_wrapper.size.x - w) * 0.5, _num(s, "nTop", 153.0), w, h))
	_plate(_bag, int(_num(s, "snoTiledStyle", 1279239)))
	var cols: int = vendors.stash_columns()
	var count: int = vendors.stash_cells().size()
	var rows := maxi(1, int(ceil(float(count) / float(cols))))
	var cell := Vector2(w / cols, h / rows)
	var line := StyleBoxFlat.new()                       # ours: the cells' lines
	line.bg_color = Color(0, 0, 0, 0.25)
	line.border_color = Color(0.32, 0.3, 0.27, 0.9)
	line.set_border_width_all(1)
	var f := _font(1300)
	for i in count:
		var ground := Panel.new()
		ground.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ground.add_theme_stylebox_override("panel", line)
		ground.position = Vector2((i % cols) * cell.x, (i / cols) * cell.y)
		ground.size = cell
		_bag.add_child(ground)
		var c := Cell.new()
		c.screen = self
		c.index = i
		c.position = ground.position + Vector2(2, 2)
		c.size = cell - Vector2(4, 4)
		if f != null:
			c.count.add_theme_font_override("font", f)
		c.count.add_theme_font_size_override("font_size", 18)
		c.count.add_theme_color_override("font_outline_color", Color.BLACK)
		c.count.add_theme_constant_override("outline_size", 4)
		_bag.add_child(c)
		_cells.append(c)
	# the page that buys a tab: Template_StashShared_PurchaseTab (Content 500 wide, spacing 30)
	var ps := _s(SHARED, "Content")
	_buy_page = _box(_wrapper, Rect2(_bag.position, _bag.size))
	_buy_page.visible = false
	var pw := _num(ps, "nWidth", 500.0)
	var txs := _s(SHARED, "PurchaseText")
	_buy_text = _label(1300, 20, _color(txs, "rgbaForeground", Color(0.7, 0.66, 0.61)))
	_buy_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_buy_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_buy_text.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_buy_text.position = Vector2((w - pw) * 0.5, 0)
	_buy_text.size = Vector2(pw, h * 0.5 - _num(ps, "nStackSpacing", 30.0) * 0.5)
	_buy_page.add_child(_buy_text)
	var pbs := _s(SHARED, "PurchaseBtn")
	_buy_button = _text_button(pbs, "")
	_buy_button.size = Vector2(_num(pbs, "nMinWidth", 300.0), 2.0 * _num(pbs, "flTextPaddingT", 8.0) + 30.0)
	_buy_button.position = Vector2((w - _buy_button.size.x) * 0.5, h * 0.5 + _num(ps, "nStackSpacing", 30.0) * 0.5)
	_buy_button.pressed.connect(_buy)
	_buy_page.add_child(_buy_button)


# Stash_Filter: the title, the check boxes, the search field.
func _make_filters() -> void:
	var s := _s(DIALOG, "Stash_Filter")
	var h := _num(s, "nHeight", 270.0)
	var box := _box(_wrapper, Rect2(0, _wrapper.size.y - h, _wrapper.size.x, h))
	_plate(box, int(_num(s, "snoTiledStyle", 1279259)))
	var st := _s(SHARED, "Template_StashShared_Filter_Stack")
	var il := _num(st, "nLeft", 15.0)
	var it := _num(st, "nTop", 20.0)
	var inner := _box(box, Rect2(il, it, box.size.x - il - _num(st, "nRight", 15.0), h - it - _num(st, "nBottom", 20.0)))
	_plate(inner, int(_num(st, "snoTiledStyle", 1279239)))
	var stack := _s(SHARED, "Template_StashShared_Filter")
	var pad := _num(stack, "nLeft", 10.0)
	# the title: BannerTemplate_ListTitle_Full (55 high: the bullet 28 x 28 at 20, the text Serif 21, capitals)
	var head := _s(WINDOWS, "BannerTemplate_ListTitle_Full_Stack")
	var hh := _num(head, "nHeight", 55.0)
	var title := _box(inner, Rect2(pad, _num(stack, "nTop", 10.0), inner.size.x - 2.0 * pad, hh))
	_plate(title, int(_num(_s(WINDOWS, "BannerTemplate_ListTitle_Full"), "snoTiledStyle", 513292)))
	var x := _num(head, "nLeft", 20.0)
	var bullet := _s(WINDOWS, "ListTitle_Icon_Bullet")
	var btex := _img(bullet, "hImageFrame")
	if btex != null:
		_picture(title, btex, Rect2(x, (hh - _num(bullet, "nHeight", 28.0)) * 0.5, _num(bullet, "nWidth", 28.0), _num(bullet, "nHeight", 28.0)))
		x += _num(bullet, "nWidth", 28.0) + _num(head, "nStackSpacing", 2.0)
	var lt := _s(WINDOWS, "ListTitle_Text")
	var name_label := _label(int(_num(lt, "snoFont", 1302)), int(_num(lt, "dwFontSize", 21)), _color(lt, "rgbaForeground", Color(0.89, 0.88, 0.85)))
	name_label.text = _t("Filters")
	name_label.uppercase = _num(lt, "bTextAllCaps", 1) != 0
	name_label.position = Vector2(x + _num(lt, "flTextPaddingL", 6.0), 0)
	name_label.size = Vector2(title.size.x * 0.5, hh)
	title.add_child(name_label)
	var cbs := _s(SHARED, "Filter_Clear_Btn")
	_clear = _text_button(cbs, _text_by_hash(cbs.get("hText")))
	_clear.size = Vector2(_text_width(_clear) + 2.0 * _num(cbs, "flTextInsetX", 30.0), _num(cbs, "nHeight", 38.0))
	_clear.position = Vector2(title.size.x - _clear.size.x - _num(_s(SHARED, "ClearFilters_Container"), "nRight", 20.0), (hh - _clear.size.y) * 0.5)
	_clear.visible = false
	_clear.pressed.connect(clear_filters)
	title.add_child(_clear)
	# the check boxes, in the record's order: the kinds of things, a divider, the rarities, a
	# divider, the quality modifiers. A box the record turns off (bActive 0) is not made.
	var host_s := _s(SHARED, FILTER_HOST)
	var gap := _num(host_s, "nHorizontalSpacing", 8.0)
	var boxes := _box(inner, Rect2(0, title.position.y + hh + _num(stack, "nStackSpacing", 27.0), inner.size.x, 42.0))
	var parts: Array = []
	var group := 0
	var at := 0.0
	for ch in raw_control(storage, SHARED, FILTER_HOST).get("arChildren", []):
		if not (ch is Dictionary):
			continue
		var f := fields_of(storage, SHARED, ch)
		if not String(f.get("__type", "")).contains("CheckBox"):
			var dt := _img(f, "hImageFrame")
			if not parts.is_empty():
				var d := _picture(boxes, dt, Rect2(at, 0, _num(f, "nWidth", 3.0), _num(f, "nHeight", 40.0)))
				parts.append(d)
				at += d.size.x + gap
			group += 1
			continue
		if f.has("bActive") and int(_num(f, "bActive", 1)) == 0:
			continue
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.toggle_mode = true
		b.size = Vector2(_num(f, "nWidth", 42.0), _num(f, "nHeight", 42.0))
		b.position = Vector2(at, 0)
		# a kind's box: the plates FilterLabel_* and the kind's picture; a rarity's: a picture per state
		_dress(b, f, ["snoTiledStyleUncheckedNormal", "snoTiledStyleUncheckedMouseOver", "snoTiledStyleCheckedNormal"],
			["hImageFrameUncheckedNormal", "hImageFrameUncheckedMouseOver", "hImageFrameCheckedNormal"])
		# a kind's picture: what the instance sets in the template's child "FilterSelection"
		# (hImageFrame; the child fills the box); else the box's own tIcon (the weapons' box
		# has both, the same drawing)
		var sel: Dictionary = overrides_of(ch).get("FilterSelection", {})
		var kind_pic := _img(sel, "hImageFrame")
		if kind_pic != null:
			_picture(b, kind_pic, Rect2(Vector2.ZERO, b.size))
		else:
			var icon := _img(f, "hImageFrameIcon")
			if icon != null:
				var iw := _num(f, "nButtonIconWidth", 40.0)
				var ih := _num(f, "nButtonIconHeight", 40.0)
				_picture(b, icon, Rect2((b.size.x - iw) * 0.5, (b.size.y - ih) * 0.5, iw, ih))
		b.tooltip_text = _text_by_hash(f.get("hTooltipText"))
		var value := int(String(f.get("szIDGeneric01", "0")))
		b.toggled.connect(_filter_toggled.bind(group, value))
		boxes.add_child(b)
		parts.append(b)
		_filter_buttons.append({"button": b, "group": group, "value": value})
		at += b.size.x + gap
	# ours: the row stands in the middle of the box
	var shift := (boxes.size.x - (at - gap)) * 0.5
	for p in parts:
		(p as Control).position.x += shift
	# TextFilter: EditInputBox (the plate ComboBoxButton, 50 high at the least, the text 45 from
	# the left), 15 off the sides and the bottom; the magnifying glass 40 x 40 at 5, alpha 80
	var es := _s(SHARED, "TextFilter")
	var eh := _num(es, "nMinHeight", 50.0)
	var el := _num(es, "nLeft", 15.0)
	_search = _text_field(es, _s(SHARED, "SearchDialog_MagnifyingGlass"), Rect2(el, inner.size.y - eh - _num(es, "nBottom", 15.0), inner.size.x - el - _num(es, "nRight", 15.0), eh))
	_search.text_changed.connect(func(t: String):
		filter["text"] = t
		refresh())
	inner.add_child(_search)


# A field for words by an EditInputBox's style `es`, with the magnifying glass `gs` in it.
func _text_field(es: Dictionary, gs: Dictionary, at: Rect2) -> LineEdit:
	var l := LineEdit.new()
	Caret.blink(l, storage)
	l.position = at.position
	l.size = at.size
	l.placeholder_text = _text_by_hash(es.get("hEditPlaceholderText"))
	l.max_length = int(_num(es, "nMaxEditChars", 300))
	l.context_menu_enabled = false
	l.caret_blink = true
	var ef := _font(int(_num(es, "snoFont", 1300)))
	if ef == null:
		ef = _font(1300)
	if ef != null:
		l.add_theme_font_override("font", ef)
	l.add_theme_font_size_override("font_size", int(_num(es, "dwFontSize", 18)))
	l.add_theme_color_override("font_color", _color(es, "rgbaForeground", Color(0.89, 0.86, 0.82)))
	l.add_theme_color_override("font_placeholder_color", _color(es, "rgbaEditPlaceholderTextForeground", Color(0.5, 0.48, 0.45)))
	var esb: StyleBox = tiled_box(int(_num(es, "snoTiledStyle", 478945)))
	if esb == null:
		var flat := StyleBoxFlat.new()
		flat.bg_color = Color(0.04, 0.035, 0.03, 0.9)
		flat.border_color = Color(0.32, 0.3, 0.27)
		flat.set_border_width_all(1)
		esb = flat
	esb = esb.duplicate()
	esb.content_margin_left = _num(es, "flTextPaddingL", 45.0)
	esb.content_margin_right = _num(es, "flTextPaddingR", 10.0)
	esb.content_margin_top = 0
	esb.content_margin_bottom = 0
	l.add_theme_stylebox_override("normal", esb)
	l.add_theme_stylebox_override("focus", esb)
	l.text_submitted.connect(func(_t2):
		if l.has_focus():
			l.release_focus())
	var gtex := _img(gs, "hImageFrame")
	if gtex != null:
		var g := _picture(l, gtex, Rect2(_num(gs, "nLeft", 5.0), (at.size.y - _num(gs, "nHeight", 40.0)) * 0.5, _num(gs, "nWidth", 40.0), _num(gs, "nHeight", 40.0)))
		g.modulate.a = _num(gs, "dwAlpha", 80.0) / 255.0
	return l


# ClosePanel of the framing: StyleButtons' ModalClose (47 x 47, its frame and the cross 20 x 20),
# at the frame's right end, nTop 4.
func _make_close(frame: Control) -> void:
	var s := _s(WINDOWS, "ClosePanel")
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.size = Vector2(_num(s, "nWidth", 47.0), _num(s, "nHeight", 47.0))
	_dress(b, s, [], ["hImageFrame", "hImageFrameMouseOver", "hImageFramePressed"])
	if not b.has_theme_stylebox_override("normal"):
		b.text = "x"
	var cross := _img(s, "hImageFrameIcon")
	if cross != null:
		var iw := _num(s, "nButtonIconWidth", 20.0)
		var ih := _num(s, "nButtonIconHeight", 20.0)
		_picture(b, cross, Rect2((b.size.x - iw) * 0.5, (b.size.y - ih) * 0.5, iw, ih))
	# ours: how far from the frame's right end (the frame's border is about 25 wide)
	b.position = Vector2(frame.size.x - b.size.x - 22.0, _num(s, "nTop", 4.0) + 8.0)
	b.pressed.connect(func(): close_asked.emit())
	frame.add_child(b)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE


# The small window that names a tab (the record's Stash_EditTabs_Overlay, 677 x 700, without its
# list of pictures): the title Stash.EditTab, the name's field, the buttons of ButtonLegend.
func _make_edit() -> void:
	var s := _s(DIALOG, "Stash_EditTabs_Overlay")
	var w := _num(s, "nWidth", 677.0)
	# the pictures' list: buttons Template_SharedStash_TabIconBtn (77 x 77, the picture 60 x 60
	# in the middle), wrapped with the list's spacing 8 (Stash_EditTabs_IconList)
	var ib := _s(SHARED, ICON_BUTTON)
	var isz := Vector2(_num(ib, "nWidth", 77.0), _num(ib, "nHeight", 77.0))
	var igap := 8.0
	var icount := tab_icon_count()
	var per_row := maxi(1, int((w - 50.0 + igap) / (isz.x + igap)))
	var irows := int(ceil(float(icount) / float(per_row)))
	var list_h := irows * (isz.y + igap)
	var h := 260.0 + list_h                              # ours: as tall as the name, the pictures and the buttons need
	_edit_box = Control.new()
	_edit_box.mouse_filter = Control.MOUSE_FILTER_STOP
	_edit_box.position = Vector2((_panel.size.x - w) * 0.5, (_panel.size.y - h) * 0.5)
	_edit_box.size = Vector2(w, h)
	_edit_box.visible = false
	_panel.add_child(_edit_box)
	if not _plate(_edit_box, int(_num(_s(DIALOG, "Stash_EditTabs_Overlay_BG"), "snoTiledStyle", 787949))):
		var flat := ColorRect.new()
		flat.color = Color(0.05, 0.045, 0.04, 1.0)
		flat.mouse_filter = Control.MOUSE_FILTER_IGNORE
		flat.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_edit_box.add_child(flat)
	var fr := _s(DIALOG, "Stash_EditTabs_Overlay_Frame")
	var frame := _box(_edit_box, Rect2(_num(fr, "nLeft", -20.0), _num(fr, "nTop", -21.0), w - _num(fr, "nLeft", -20.0) - _num(fr, "nRight", -20.0), h - _num(fr, "nTop", -21.0) - _num(fr, "nBottom", -19.0)))
	_plate(frame, int(_num(fr, "snoTiledStyle", 478976)))
	var ts := _s(DIALOG, "Title")
	var head := _label(int(_num(ts, "snoFont", 174866)), int(_num(ts, "dwFontSize", 30)), Color(0.89, 0.86, 0.82))
	head.text = _t("EditTab")
	head.uppercase = true
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.position = Vector2(0, 14)
	head.size = Vector2(w, 50)
	_edit_box.add_child(head)
	var ns := _s(DIALOG, "Stash_EditTabs_ChestName")
	_edit_name = LineEdit.new()
	Caret.blink(_edit_name, storage)
	_edit_name.size = Vector2(_num(ns, "nWidth", 560.0), _num(ns, "nHeight", 60.0))
	_edit_name.position = Vector2((w - _edit_name.size.x) * 0.5, 84)
	_edit_name.max_length = 24                           # ours
	_edit_name.context_menu_enabled = false
	var f := _font(1300)
	if f != null:
		_edit_name.add_theme_font_override("font", f)
	_edit_name.add_theme_font_size_override("font_size", int(_num(ns, "dwFontSize", 21)))
	_edit_name.add_theme_color_override("font_color", _color(ns, "rgbaForeground", Color(0.7, 0.66, 0.61)))
	var nsb: StyleBox = tiled_box(int(_num(ns, "snoTiledStyle", 478945)))
	if nsb != null:
		nsb = nsb.duplicate()
		nsb.content_margin_left = _num(ns, "flTextPaddingL", 10.0)
		nsb.content_margin_top = 0
		nsb.content_margin_bottom = 0
		_edit_name.add_theme_stylebox_override("normal", nsb)
		_edit_name.add_theme_stylebox_override("focus", nsb)
	_edit_name.text_submitted.connect(func(_t2): _close_edit(true))
	_edit_box.add_child(_edit_name)
	var row_w := per_row * isz.x + (per_row - 1) * igap
	for i in icount:
		var pb := Button.new()
		pb.focus_mode = Control.FOCUS_NONE
		pb.toggle_mode = true
		pb.size = isz
		pb.position = Vector2((w - row_w) * 0.5 + (i % per_row) * (isz.x + igap), 160.0 + (i / per_row) * (isz.y + igap))
		_dress(pb, ib, [], ["hImageFrame", "hImageFrameMouseOver", "hRadioButtonImageFrame"])
		var ptex := tab_icon(i, 0)
		if ptex != null:
			var ps := Vector2(60, 60)                    # ClanIcon_Icon
			_picture(pb, ptex, Rect2((isz - ps) * 0.5, ps))
		pb.pressed.connect(_pick_icon.bind(i))
		_edit_box.add_child(pb)
		_edit_icons.append(pb)
	var x := w * 0.5
	for pair in [["Stash_EditTabs_Confirm", true], ["Stash_EditTabs_Close", false]]:
		var bs := _s(DIALOG, String(pair[0]))
		var b := _text_button(bs, _text_by_hash(bs.get("hText")))
		var bw := maxf(_num(bs, "nMinWidth", 150.0), _text_width(b) + _num(bs, "flTextPaddingL", 25.0) + _num(bs, "flTextPaddingR", 25.0))
		b.size = Vector2(bw, 2.0 * _num(bs, "flTextPaddingT", 8.0) + 30.0)
		b.position = Vector2(x - bw - 7.0 if bool(pair[1]) else x + 7.0, h - b.size.y - 24.0)
		b.pressed.connect(_close_edit.bind(bool(pair[1])))
		_edit_box.add_child(b)


func _pick_icon(i: int) -> void:
	_edit_icon = i
	for k in _edit_icons.size():
		(_edit_icons[k] as Button).set_pressed_no_signal(k == i)


func _open_edit() -> void:
	if buying:
		return
	_pick_icon(int(vendors.stash_tab_icon(int(vendors.stash_tab))))
	_edit_name.text = vendors.stash_tab_name(int(vendors.stash_tab))
	_edit_name.placeholder_text = _chest_name(int(vendors.stash_tab), true)
	_edit_box.visible = true
	_edit_box.move_to_front()
	_edit_name.grab_focus()


func _close_edit(keep: bool) -> void:
	if keep:
		vendors.stash_rename(int(vendors.stash_tab), _edit_name.text)
		vendors.stash_set_icon(int(vendors.stash_tab), _edit_icon)
	if _edit_name.has_focus():
		_edit_name.release_focus()
	_edit_box.visible = false
	refresh()


# ---- showing ----

## Shows the window (made at its first showing: its records are read then, or were by read_ahead).
func open() -> void:
	if _root == null:
		_make()
	buying = false
	visible = true
	refresh()


func close() -> void:
	visible = false
	if _search != null and _search.has_focus():
		_search.release_focus()
	if _edit_box != null:
		_edit_box.visible = false
		if _edit_name.has_focus():
			_edit_name.release_focus()


func thing(index: int) -> Dictionary:
	return vendors.stash_cell(int(vendors.stash_tab), index)


func filtering() -> bool:
	return not (filter.types as Dictionary).is_empty() or not (filter.rarities as Dictionary).is_empty() or not (filter.modifiers as Dictionary).is_empty() or String(filter.text).strip_edges() != ""


func clear_filters() -> void:
	filter = {"types": {}, "rarities": {}, "modifiers": {}, "text": ""}
	for e in _filter_buttons:
		(e.button as Button).set_pressed_no_signal(false)
	if _search != null:
		_search.text = ""
	refresh()


func _filter_toggled(on: bool, group: int, value: int) -> void:
	var part: Dictionary = filter[["types", "rarities", "modifiers"][clampi(group, 0, 2)]]
	if on:
		part[value] = true
	else:
		part.erase(value)
	refresh()


# The chest's name: its own, else ClanBank.ChestNumber "Skrzynia {s1}".
func _chest_name(tab: int, plain := false) -> String:
	var own: String = "" if plain else vendors.stash_tab_name(tab)
	return own if own != "" else GameText.plain(_raw_text(BANK_TEXTS, "ChestNumber"), {"values": {"s1": str(tab + 1)}})


## Writes the chest's state into the window.
func refresh() -> void:
	if _root == null or not visible:
		return
	_fill_tabs()
	var tab := int(vendors.stash_tab)
	_title_text.text = _t("PurchaseStashTab") if buying else _chest_name(tab)
	_edit_button.visible = not buying
	_bag.visible = not buying
	_buy_page.visible = buying
	_clear.visible = filtering()
	if buying:
		var price: int = vendors.stash_tab_price()
		_buy_text.text = _t("PurchaseTabText", {"s1": str(vendors.stash_cells(0).size())})
		_buy_button.text = "%s %s" % [_t("BuyTab"), host._number(price) if host != null else str(price)]
		_buy_button.disabled = price < 0 or int(inventory.gold()) < price
		return
	var on := filtering()
	var list: Array = vendors.stash_cells(tab)
	for c: Cell in _cells:
		var inst: Dictionary = list[c.index] if c.index < list.size() else {}
		if inst.is_empty():
			c.icon.texture = null
			c.count.text = ""
			ItemPlate.clear(c.back)
			continue
		c.icon.texture = _icon(inst)
		var n := int(inst.get("count", 1))
		c.count.text = str(n) if n > 1 else ""
		# the game's plate in the quality's colour (ui_item_plate.gd, shared with the bag)
		var q := int(inst.get("quality", 0))
		ItemPlate.dress(c.back, host._quality_color(q) if host != null else Color.WHITE)
		# ours: a thing the filters do not let through is dimmed
		var dim := 1.0 if not on or vendors.stash_matches(inst, filter) else Rules.num("vendors.stash_filter_dim", 0.2)
		c.icon.modulate = Color(dim, dim, dim, 1.0)
		c.back.modulate = Color(1, 1, 1, dim)
		c.over.add_theme_stylebox_override("panel", _highlight)


# The row of tabs: one per chest, then the button that buys one more (while one can be bought).
func _fill_tabs() -> void:
	for ch in _tabs_row.get_children():
		_tabs_row.remove_child(ch)
		ch.queue_free()
	var ts := _s(DIALOG, "Stash_tab_1")
	var w := _num(ts, "nWidth", 66.0)
	var h := _num(ts, "nHeight", 60.0)
	var gap := _num(_s(DIALOG, "stash_tabs"), "nStackSpacing", 3.0)
	var count: int = vendors.stash_tab_count()
	var can_buy: bool = vendors.stash_tab_price() >= 0
	var ps := _s(DIALOG, "Stash_Tab_Purchase")
	var pw := _num(ps, "nWidth", 55.0)
	var total := count * w + (count - 1) * gap + ((gap + pw) if can_buy else 0.0)
	var x := (_tabs_row.size.x - total) * 0.5
	var on := filtering()
	for i in count:
		var chosen := i == int(vendors.stash_tab) and not buying
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.position = Vector2(x, 0)
		b.size = Vector2(w, h)
		_sounds(b, ts, func(): return chosen)
		# the plates BtnTab_Unselected / UnselectedOver; the chosen tab keeps BtnTab_Selected
		if chosen:
			_dress(b, ts, ["snoBtnTiledStyleSelectedNormal", "snoBtnTiledStyleSelectedMouseOver", "snoBtnTiledStyleSelectedPressed", "snoBtnTiledStyleSelectedNormal"], [])
		else:
			_dress(b, ts, ["snoBtnTiledStyleNormal", "snoBtnTiledStyleMouseOver", "snoBtnTiledStyleSelectedNormal", "snoBtnTiledStyleDisabled"], [])
		# the tab's own picture (bright on the chosen tab); the template's when the sheet is not found
		var pic := tab_icon(int(vendors.stash_tab_icon(i)), 1 if chosen else 0)
		if pic == null:
			pic = _img(ts, "hImageFrameIconPressed" if chosen else "hImageFrameIcon")
		if pic != null:
			_picture(b, pic, Rect2(_num(ts, "fLeft", 10.0), _num(ts, "fTop", 9.0), _num(ts, "nButtonIconWidth", 48.0), _num(ts, "nButtonIconHeight", 48.0)))
		b.tooltip_text = _chest_name(i)
		b.pressed.connect(_pick_tab.bind(i))
		# a thing dragged onto a tab goes to that tab
		b.set_drag_forwarding(Callable(), func(_at, data): return can_drop(data), func(_at, data): drop(data, i, -1))
		if on:
			# FilterQualifiedCount: how many of the tab's things pass the filters
			var fq := _s(SHARED, "FilterQualifiedCount")
			var n := _label(int(_num(fq, "snoFont", 1300)), int(_num(fq, "dwFontSize", 20)), _color(fq, "rgbaForeground", Color.WHITE))
			n.text = str(vendors.stash_matching(i, filter))
			n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			n.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
			n.add_theme_color_override("font_outline_color", Color.BLACK)
			n.add_theme_constant_override("outline_size", 4)
			n.position = Vector2(0, 0)
			n.size = Vector2(w - _num(fq, "nRight", 2.0) - 2.0, h - _num(fq, "nBottom", 1.0))
			b.add_child(n)
		_tabs_row.add_child(b)
		x += w + gap
	if can_buy:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.size = Vector2(pw, _num(ps, "nHeight", 59.0))
		b.position = Vector2(x, (h - b.size.y) * 0.5)
		_sounds(b, ps, func(): return buying)
		_dress(b, ps, [], ["hImageFrame", "hImageFrame", "hImageFrame"])
		var plus := _img(ps, "hImageFrameIconSelected" if buying else "hImageFrameIcon")
		if plus != null:
			var iw := _num(ps, "nButtonIconWidth", 32.0)
			var ih := _num(ps, "nButtonIconHeight", 32.0)
			_picture(b, plus, Rect2((b.size.x - iw) * 0.5, (b.size.y - ih) * 0.5, iw, ih))
		b.tooltip_text = _text_by_hash(ps.get("hScreenReaderText"))
		b.pressed.connect(func():
			buying = true
			refresh())
		_tabs_row.add_child(b)


func _pick_tab(i: int) -> void:
	buying = false
	vendors.stash_tab = clampi(i, 0, int(vendors.stash_tab_count()) - 1)
	if host != null:
		host._tip.visible = false
	refresh()


func _buy() -> void:
	if vendors.stash_buy_tab(inventory) == "":
		buying = false
		vendors.stash_tab = int(vendors.stash_tab_count()) - 1
	refresh()


# ---- the mouse ----

func _hovered(c: Cell) -> void:
	var inst := thing(c.index)
	c.over.visible = not inst.is_empty()
	if host != null and not inst.is_empty():
		host._settle()
		host._show_tip(c, inst)


func _unhovered(c: Cell) -> void:
	c.over.visible = false
	if host != null:
		host._tip.visible = false


# A right click or a double click: the thing goes into the bag.
func _take(index: int) -> void:
	var inst := thing(index)
	if inst.is_empty():
		return
	if host != null:
		host._settle()
	if vendors.stash_take(int(vendors.stash_tab), index, inventory) == "":
		did.emit("stash_take", inst)
		if host != null:
			host._tip.visible = false
	refresh()


## Whether what is dragged can be let go over the chest: a thing of the bag (ui_inventory.gd's
## drag: {"inventory_cell": cell with tab and index}; a worn thing is taken off first) or a thing
## of the chest ({"stash_cell": {tab, index}}).
func can_drop(data: Variant) -> bool:
	if not visible or buying or not (data is Dictionary):
		return false
	if data.has("stash_cell"):
		return true
	if not data.has("inventory_cell"):
		return false
	var c = data.inventory_cell
	return c != null and ("tab" in c) and int(c.tab) >= 0 and not (inventory.cell(int(c.tab), int(c.index)) as Dictionary).is_empty()


## Lets it go: onto the tab `tab` (-1: the shown one) and the cell `cell` (-1: the first free one).
func drop(data: Variant, tab := -1, cell := -1) -> void:
	if not can_drop(data):
		return
	if host != null:
		host._settle()
	var to_tab := int(vendors.stash_tab) if tab < 0 else tab
	if data.has("stash_cell"):
		vendors.stash_move(int(data.stash_cell.tab), int(data.stash_cell.index), to_tab, cell)
	else:
		put(int(data.inventory_cell.tab), int(data.inventory_cell.index), to_tab, cell)
	refresh()


## Puts a cell of the bag into the chest: "" | "empty" | "full".
func put(bag_tab: int, index: int, tab := -1, cell := -1) -> String:
	var kept: Dictionary = inventory.cell(bag_tab, index)
	var why: String = vendors.stash_put(inventory, bag_tab, index, tab, cell)
	if why == "":
		did.emit("stash_put", kept)
	refresh()
	return why


func _icon(inst: Dictionary) -> Texture2D:
	return host._icon(inst) if host != null else null
