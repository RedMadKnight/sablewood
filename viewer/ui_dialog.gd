# 10 M12: draws one of the game's UI dialogs (group 46, docs/11_ui.md) as Godot controls.
# Our own layout rules (HYPOTHESIS, docs/11 UI3), to be checked against the game:
#   anchoring 0 left/top, 1 centre, 2 right/bottom, 3 stretch with the n* values as insets;
#   a missing anchoring is 0; a missing size is the parent's (stretch) or the content's.
#   Stack panels place their children one after another (bHorizontal, nStackSpacing).
# Templates of the same dialog are instanced with their overrides; a template is named by the GBID
# hash of its name (templates_by_hash). Templates and parent styles in other dialogs are not
# followed yet.
# Units are pixels at 1920 x 1200; `root` is that size and the caller scales it.
extends RefCounted

const DESIGN := Vector2(1920, 1200)
const PIECE_SCALE := 0.5         # the windows' pictures hold two pixels for one of the design
const Storyboards = preload("res://viewer/ui_storyboard.gd")
const GameText = preload("res://viewer/game_text.gd")   # the game's text markup
const Rules = preload("res://viewer/rules.gd")
const UiSound = preload("res://viewer/ui_sound.gd")     # the controls' own sounds (click, mouse-over, open, close)

var storage                      # SwStorage
var ui                           # SwUi
var dialog: Dictionary
const HANDLE_END := 12.0         # the handle's picture is 104 high with a frame: its ends are not stretched (ours)
var dialog_id := -1              # the dialog build() was given (ui_sound.gd finds the controls' sounds in it)
var nodes := {}                  # control name -> Control (the first of that name)
var hidden := {}                 # control names not to draw
var for_list := false            # its sheets count for the list of sheets read ahead (see read_ahead)
var root_only := []              # when not empty: of the dialog root's children only these are built,
                                 # the others stand as empty hidden controls (a screen with several
                                 # layouts of which one is shown)
# Templates found by their name hash (_template_of). Off by default: it instances more of every
# dialog (the menu's, the minimap's and the tracker's trees grow), and each screen has to be looked
# at before it is turned on there. On for the bottom bar (hud.gd).
var templates_by_hash := false
# A centred control offset by nLeft alone (its nRight a leftover of the editor). Measured: the
# ActionBar's ManaBall, ConversationSubtitle's ribbon (nRight 1120, centred on the screen only
# without it), the login dialog's fields (centred exactly). Off by default: it moves the splash's
# and the character creation's buttons, which have to be looked at first.
var centre_by_left := false
var patch := {}                  # control name -> {field: number}: our own layout fixes, applied last
# The record's links to OTHER dialogs followed (off by default: every screen has to be looked at
# before it is turned on there; on for the personalisation screen, wardrobe.gd):
#   hTemplate of another dialog   the template found there by its name hash (Customization 2083837
#                                 instances Customization_Templates 2083838, StyleWindows 207620,
#                                 MainInGameMenu 142317, ...); an override may name the template
#                                 of the control it overrides (the "_ContentSlot:" windows); the
#                                 children an instance has of its own are added to the template's
#   hParentStyle                  the named style (ptStyles) of the dialog it names, under the
#                                 control's own fields (StyleButtons 3944: SmallFramed_Button, ...)
#   bActive 0                     the control is made, not shown (the screen's code shows it)
#   eVisibilityCondition 1        HYPOTHESIS: shown with a controller only (every "Controller_*"
#                                 legend has 1, the mouse and keyboard ones 0, texts inside -1)
#   unk_52796f5 1                 HYPOTHESIS: a stack's child that takes the room the others
#                                 leave, shared equally (FrameTopDivider's CenterLeft and
#                                 CenterRight around its 85-wide Center; the two RedirectFocus
#                                 windows around a slot group's slots, which stand centred)
#   a stretched child             does not widen what encloses it (its nWidth is the editor's)
#   eResizeToFit on a button      HYPOTHESIS: 1 both ways, 2 its width, 3 its height hug the
#                                 text and its padding (the top bar's tabs: 2, with nHeight 50)
#   a button's picture            drawn at half its frame's size (HYPOTHESIS: the frames are made
#                                 at twice the design's size, as the tiled styles' flImageScale
#                                 0.5 says of theirs; the tab's 90 x 99 picture in a 50-high tab)
#   bMirrorY, flRotation          a picture upside down; a control turned about its middle, degrees
#                                 clockwise (HYPOTHESIS: the sign; an arrow pair has 90 and -90)
#   eImageFitType 2, 5, 6         the picture keeps its proportions in the control's middle
#                                 (HYPOTHESIS: RankBreakline_SR, a line 4 x 81, stands in 20 x 55)
#   Blinker, Pip                  with bBlinkForever the alpha swings between 1 and
#                                 flBlinkerMinAlpha, flBlinkerAlphaSpeed of it a second (HYPOTHESIS),
#                                 and the picture turns flBlinkerRotationSpeed degrees a second
#   nOutlineStrength              the text's outline in pixels, black (HYPOTHESIS: no colour is told)
#   bShrinkToFit, nFontSizeFallback  a text too large for its control gets smaller, down to the
#                                 fallback size; without bShrinkToFit it takes that size at once
#                                 (HYPOTHESIS). OURS: how small when there is no fallback (text.shrink_least)
#   nButtonPressHorizontal, ...Vertical  a pressed button's text and picture move so many pixels
#   rgbaButtonDisabledColor       the tint of a button's look when it cannot be pressed
# For every window, linked or not:
#   bReverseOrder 1               a stack's last child stands first (Crafter_Nav_tabs: the contents,
#                                 860 high, are the first child and the header the last but one;
#                                 Achievement_Item_Stack: the picture left of its text)
#   eLayoutBehavior 1             HYPOTHESIS: a stack's children are pushed to its far end
#                                 (CostToCraft, the chat, the bag's notices)
#   eTextJustifyVertical 1, 3     top, bottom (HYPOTHESIS: the speaker's name on its line, a
#                                 stack's count: 3; a text in a high box: 1); the others centred
#   nMaxWidth, nMaxHeight         the largest size of a control that is not a text and is not
#                                 stretched (HYPOTHESIS: nothing tells where a stretched one would stand)
#   tIcon (not in the native style) a button's picture in its middle, read from the record
#   tMargins across a stack       its children stand inside them; a far-anchored child's margin
#                                 counts in its parent's content size
#   WrapPanel                     its children in rows, left to right, a new row when the next
#                                 does not fit (nHorizontalSpacing, nVerticalSpacing)
#   nMinWidth / nMinHeight        the least size; bMirrorX; bTextAllCaps; eTextJustify (HYPOTHESIS:
#                                 0 and 1 left, 2 centre, 3 right: measured on the screen's titles)
#   buttons                       their states' looks from the tiled styles (snoBtnTiledStyle*) or
#                                 images, their text colours (rgbaForeground*), a radio button's
#                                 "Selected" states as the pressed look of a toggle
var linked := false
## With `linked`: a stack, and a control that encloses its children (bEncloseChildren), is at least as large as they are, though
## its record has a size (HYPOTHESIS: the regions' window, Overlay_Stack: nWidth 1000, holds rows of 1640, 1610 and 1638, and its
## frame goes round them). Asked for by the window: in others nobody has looked at it.
var grows := false
## Controls that are a point for their children to stand round, of no size themselves (the wheel's Wheel_Inputs: the record gives
## it none, and its eight places tell their distance from one middle).
var points := {}
var _icons := {}                 # dialog id -> _raw_icons()
var _unwired: Array = []        # [dialog id, name, control] made off the main thread
var _others := {}                # dialog id -> ui.dialog() (the dialogs `linked` follows)
static var _textures := {}              # texture SNO -> ImageTexture
static var _fonts := {}                 # font SNO -> FontFile
var _tiled := {}                 # tiled style SNO -> Dictionary
var on_click: Callable           # called with (control name, control) for buttons
var missing_images := 0
var main: Control = null         # the dialog's root control (the first child of build's result)
var storyboards := []            # the Storyboard2 controls: {name, control, sno, activate}
var player: Node = null          # plays them (ui_storyboard.gd), a child of build's result


# The interface's globals: GlobalUIData, the globals' (group 21) record named "ui". Read once.
static var _globals := {}
static var _globals_from = null
static func ui_globals(st) -> Dictionary:
	if st == null:
		return {}
	if _globals_from != st:
		var got := {}
		for e in st.toc_entries(GameText.GLOBALS_GROUP):
			if String(e.name) == "ui":
				var j = JSON.parse_string(st.record_json(int(e.id)))
				if j is Dictionary and j.get("ptContent") is Array and not (j.ptContent as Array).is_empty():
					got = j.ptContent[0]
		_globals = got
		_globals_from = st
	return _globals


## A scroll bar's handle: [at rest, under the mouse, pressed] of GlobalUIData.tScrollbarStyles[style].
## The entry has five elements of three pictures; HYPOTHESIS by the pictures themselves: the handle,
## the arrows up and down, the track twice. A scroll box that names no eScrollbarStyle has the
## first style (HYPOTHESIS: none of the game's lists names one). [] when it has no such picture.
func scroll_handles(style := 0) -> Array:
	var styles: Array = ui_globals(storage).get("tScrollbarStyles", [])
	if style < 0 or style >= styles.size():
		return []
	var parts: Array = (styles[style] as Dictionary).get("tElements", [])
	var out := []
	for h in ((parts[0] as Dictionary).get("hStateImages", []) if not parts.is_empty() else []):
		var f: Dictionary = ui.frame(int(h)) if h != null and int(h) != 0 else {}
		var tex := _texture(int(f.texture)) if not f.is_empty() else null
		if tex == null:
			return []
		var b := StyleBoxTexture.new()
		b.texture = tex
		b.region_rect = Rect2((f.uv as Rect2).position * tex.get_size(), (f.uv as Rect2).size * tex.get_size())
		b.texture_margin_top = HANDLE_END
		b.texture_margin_bottom = HANDLE_END
		b.set_content_margin_all(0)
		out.append(b)
	return out


## Tips taller than `room` moved by the mouse's wheel: GlobalUIData.flTooltipScrollSpeedKBM (70;
## HYPOTHESIS: template pixels a turn). `k`: a template pixel on the screen. True when one moved.
static func tip_wheel(e: InputEvent, tips: Array, room: Rect2, k: float, st) -> bool:
	var mb := e as InputEventMouseButton
	if mb == null or not mb.pressed or not (mb.button_index in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP]):
		return false
	var by := float(ui_globals(st).get("flTooltipScrollSpeedKBM", 70.0)) * k * (-1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN else 1.0)
	var moved := false
	for t in tips:
		if t == null or not (t as Control).is_visible_in_tree() or t.size.y <= room.size.y - 16.0:
			continue
		t.global_position.y = clampf(t.global_position.y + by, room.end.y - t.size.y - 8.0, room.position.y + 8.0)
		moved = true
	return moved


func _init(p_storage, p_ui) -> void:
	storage = p_storage
	ui = p_ui


# ---- the one reader of the picture frames ----

# SwUi.build_frames makes the index of the picture frames from the game's files, the same
# every time, in 1.1 to 1.3 s; the menu, the loading screen's tip, the reading ahead, the HUD and
# the wardrobe each made their own. One is made here, once (under a lock: the first asker builds,
# another waits), and shared. In the module (native/src/sw_ui.cpp) a reader's state is the
# index, written by build_frames alone, and the text of its last error, written by dialog(),
# tiled_style() and font() when they fail; frame() only reads the index. Those three take the
# storage, which one thread uses at a time already (_storage_now), so two threads do not call
# them at once; frame() from two threads reads a finished index. Made anew for another storage.
static var _reader = null
# ---- a dialog's record as it is, for every window ----

# The windows read some fields the native module does not hand over (pictures of buttons, styles)
# from the record itself. One copy for all of them, by the dialog; nothing writes into it. A
# record nobody asked for in `keep_ms` is let go (let_go_records): it is read again in 7 to 35 ms,
# and kept it takes 1.3 to 4.6 MB.
static var _raws := {}                       # dialog SNO -> [record, {template name's hash: template} or null, ms it was asked for]
static var _raws_lock := Mutex.new()
static func raw_record(st, id: int) -> Dictionary:
	_raws_lock.lock()
	var had = _raws.get(id)
	if had != null:
		had[2] = Time.get_ticks_msec()
	_raws_lock.unlock()
	if had != null:
		return had[0]
	if st == null:
		return {}
	var j = JSON.parse_string(st.record_json(id))
	var r: Dictionary = j if j is Dictionary else {}
	_raws_lock.lock()
	if _raws.has(id):
		r = _raws[id][0]
	else:
		_raws[id] = [r, null, Time.get_ticks_msec()]
	_raws_lock.unlock()
	return r


## A template of a dialog's record by the hash of its name ({} when there is none).
static func raw_template(st, id: int, name_hash_wanted: int) -> Dictionary:
	var r := raw_record(st, id)
	_raws_lock.lock()
	var kept = _raws.get(id)
	var by = kept[1] if kept != null else null
	_raws_lock.unlock()
	if by == null:
		by = {}
		for t in r.get("tTemplates", []):
			if t is Dictionary:
				var h := name_hash(String(t.get("szName", "")))
				if not by.has(h):
					by[h] = t
		_raws_lock.lock()
		if _raws.has(id):
			_raws[id][1] = by
		_raws_lock.unlock()
	return (by as Dictionary).get(name_hash_wanted, {})


## Lets go of the records nobody asked for in `keep_ms`; how many.
static func let_go_records(keep_ms: int) -> int:
	var gone: Array = []                      # freed after the lock is given back
	var now := Time.get_ticks_msec()
	_raws_lock.lock()
	for id in _raws.keys():
		if now - int(_raws[id][2]) >= keep_ms:
			gone.append(_raws[id])
			_raws.erase(id)
	_raws_lock.unlock()
	return gone.size()


## Lets go of the sheets of pictures that nothing shows (only the list of sheets holds them) and
## nobody asked for in `keep_ms`, but for those of `but`: [how many, MB, how many are left]. On the main
## thread, with the worker idle.
## A sheet asked for later is read again (4 to 80 ms).
static var _sheet_asked := {}                 # texture SNO -> ms it was last asked for
static var _sheets_gone := {}                 # texture SNO -> true: let go once
static var sheets_again := 0                  # for the log: sheets let go and then read again
static func let_go_sheets(keep_ms: int, but := {}) -> Array:
	var now := Time.get_ticks_msec()
	var n := 0
	var bytes := 0.0
	_ahead_lock.lock()
	for id in _textures.keys():
		var tex: Texture2D = _textures[id]
		if but.has(id) or tex == null:
			continue
		if not _sheet_asked.has(id):
			_sheet_asked[id] = now              # made ahead, never asked for: counted from now
		if now - int(_sheet_asked[id]) < keep_ms or tex.get_reference_count() > 2:   # 2: the list and `tex` here
			continue
		n += 1
		var fmt: int = (tex as ImageTexture).get_format() if tex is ImageTexture else Image.FORMAT_RGBA8
		bytes += float(tex.get_width() * tex.get_height()) * (0.5 if fmt == Image.FORMAT_DXT1 else (1.0 if fmt in [Image.FORMAT_DXT3, Image.FORMAT_DXT5, Image.FORMAT_BPTC_RGBA] else 4.0))
		_sheets_gone[id] = true
		_textures.erase(id)
		_sheet_asked.erase(id)
	var left := _textures.size()
	_ahead_lock.unlock()
	return [n, bytes / 1048576.0, left]


static var _reader_of := 0                   # the storage it was built from (instance id)
static var _reader_lock := Mutex.new()
static var reader_frames := 0                # the frames in its index
static func shared_reader(st):
	if st == null:
		return null
	_reader_lock.lock()
	if _reader == null or _reader_of != st.get_instance_id():
		var from := Time.get_ticks_msec()
		var made = ClassDB.instantiate("SwUi")
		if made != null:
			reader_frames = int(made.build_frames(st))
			_reader = made
			_reader_of = st.get_instance_id()
			print("ui dialog: the picture frames' index built once, %d frames, %d ms" % [reader_frames, Time.get_ticks_msec() - from])
	var r = _reader
	_reader_lock.unlock()
	return r


# ---- read ahead on the worker, under the loading screen ----

# What the screens' first builds cost most is unpacking the sheets of pictures their controls
# show (storage.texture_image: the bar some 60 sheets, the character panel some 27), then the
# read of each dialog's record. read_ahead does both on the game's worker while the world
# loads: the records of `dialogs` and of the dialogs those name (templates' and parent styles'
# own), and every sheet a picture or a tiled style of them shows, kept as images; the main
# thread makes a texture of an image when a control first asks for the sheet (_texture). build()
# takes its record from here once. `only`: dialog id -> the root's children that will be built
# (as root_only). With a reader of its own, its index of frames built: take_reader() hands it
# to the first screen built, which then need not build its own. drop_ahead() lets go of what
# nothing asked for. No node is touched.
static var _ahead_images := {}               # texture SNO -> Image
static var _ahead_records := {}              # dialog SNO -> ui.dialog()
static var _ahead_reader = null              # the SwUi that read them, its frames built
static var _ahead_lock := Mutex.new()
#
# `used_path`: a file of the program's own that narrows the next run's reading. The first run
# reads every dialog the listed ones name and unpacks every sheet any of them shows (of 193
# sheets the screens asked for 91). drop_ahead() then writes there the sheets that were made
# textures and the named dialogs that were asked for, and a later run with the same list of
# dialogs reads only those. A sheet the file does not know is unpacked on the main thread when
# asked for, as without any reading ahead. `mark` names the game's data the list is good for
# (its build and the texts' language): a file with another mark is not used and the search is
# whole again. The file grows: each run adds what it used to what the file held, since a screen
# opened in one run and not in the next still wants its sheets.
#
# The list is in two parts. "sheets": those made textures before the loading picture left
# (shown(), which the HUD calls then): read under the picture. "late": those first asked for
# after it (the panel's other pages, a shop): read by read_later(), a part per call, in jobs
# the HUD gives the worker once the world is shown and whenever it is idle; adopt_later()
# makes them textures on the main thread. A file without the two parts (LIST_FORM) is not used.
#
# Only the sheets asked for by a builder of a listed dialog count (or by one whose maker set
# `for_list`: the panel's builders of the dialogs its templates come from), and a sheet no such
# builder asked for in LIST_RUNS runs in a row leaves the list (OURS, rule ui.sheet_list_runs):
# the file keeps, by sheet, the runs since it was last asked for.
const LIST_FORM := 3
static var _ahead_listed := {}               # the listed dialogs (dialog SNO -> true)
static var _ahead_used := {}                 # the sheets asked for this run by the builders that count
static var _ahead_kept := {}                 # the file as read_ahead found it ({} when not usable)
static var _ahead_late: Array = []           # the late sheets not read yet
static var _ahead_late_all := {}             # every late sheet of the list
static var _ahead_shown_at := 0               # when the loading picture left (ms; 0: not yet)
static var _ahead_early = null               # the sheets that were textures when the picture left (null: not marked)
static var _ahead_path := ""
static var _ahead_for := ""                  # the list of dialogs the reading was for (the file's key)
static var _ahead_asked := {}                # named dialogs asked for (dialog SNO -> true)
static var _ahead_plates := {}               # tiled style SNO -> {style, image (cut, scaled), w, h (before the scale)}
static func read_ahead(st, dialogs: Array, only := {}, used_path := "", mark := "", text_lists := []) -> void:
	var from := Time.get_ticks_msec()
	# the lists of texts the screens' builds read their first text of (a list's first text is
	# read whole, a quarter of a second: the bar's key names, the panel's "no title"); the
	# storage keeps a list once read
	for list in text_lists:
		if st != null and int(list) > 0:
			st.texts(int(list))
	var texts_ms := Time.get_ticks_msec() - from
	from = Time.get_ticks_msec()
	var reader = shared_reader(st)
	if reader == null or st == null:
		return
	var frames_ms := Time.get_ticks_msec() - from
	_ahead_path = used_path
	_ahead_for = "%s|%s%s" % [mark, str(dialogs), str(only)]
	var known := {}
	if used_path != "" and FileAccess.file_exists(used_path):
		var kept = JSON.parse_string(FileAccess.get_file_as_string(used_path))
		if kept is Dictionary and String(kept.get("for", "")) == _ahead_for and int(kept.get("form", 0)) == LIST_FORM and kept.get("sheets") is Dictionary and kept.get("late") is Dictionary and kept.get("records") is Array:
			known = kept
	var late: Array = []
	var late_all := {}
	for x in known.get("late", {}):
		late.append(int(x))
		late_all[int(x)] = true
	var listed_now := {}
	for x in dialogs:
		listed_now[int(x)] = true
	_ahead_lock.lock()
	_ahead_listed = listed_now
	_ahead_kept = known
	_ahead_late = late
	_ahead_late_all = late_all
	_ahead_lock.unlock()
	var todo: Array = dialogs.duplicate()
	var listed := todo.size()
	if not known.is_empty():
		todo.append_array(known.records)
	var seen := {}
	var handles := {}
	var tiled := {}
	var at := 0
	while at < todo.size():
		var id := int(todo[at])
		at += 1
		if id <= 0 or seen.has(id):
			continue
		seen[id] = true
		var d: Dictionary = reader.dialog(st, id)
		_ahead_lock.lock()
		_ahead_records[id] = d
		_ahead_lock.unlock()
		if not known.is_empty():
			continue                          # the sheets are known: the record is not searched
		var named := {}
		_ahead_walk(d, only.get(id, []), handles, tiled, named)
		if at <= listed:                      # the dialogs a listed one names, not theirs in turn
			for n in named:
				todo.append(int(n))
	var records_ms := Time.get_ticks_msec() - from - frames_ms
	for sno in tiled:
		var t: Dictionary = reader.tiled_style(st, int(sno))
		var pictures = t.get("images", {})
		if pictures is Dictionary:
			for k in pictures:
				handles[int(pictures[k])] = true
	var sheets := {}
	for h in handles:
		var fr: Dictionary = reader.frame(int(h))
		if not fr.is_empty():
			sheets[int(fr.texture)] = true
	for tex in known.get("sheets", {}):
		sheets[int(tex)] = true
	var unpacked := 0
	for tex in sheets:
		_ahead_lock.lock()
		var have: bool = _textures.has(int(tex)) or _ahead_images.has(int(tex))
		_ahead_lock.unlock()
		if have:
			continue
		var img: Image = Game.picture(st, int(tex))   # in the game's blocks where it can be
		if img == null:
			continue
		_ahead_lock.lock()
		_ahead_images[int(tex)] = img
		_ahead_lock.unlock()
		unpacked += 1
	# the buttons' plates the last run made (tiled_stylebox: an NSlice picture cut out of its
	# sheet and scaled, 11 of them 0.6 s on the main thread): cut and scaled here, of the sheets
	# just unpacked; the main thread makes the texture and the box (_tiled_stylebox_made)
	var cut_from := Time.get_ticks_msec()
	var cut := 0
	var plain := {}
	for sno in known.get("plates", []):
		var t: Dictionary = reader.tiled_style(st, int(sno))
		var kind := String(t.get("type", "")) if not t.is_empty() else ""
		var pictures: Dictionary = t.get("images", {}) if not t.is_empty() else {}
		if kind == "NSlice":
			var piece := _ahead_region(st, reader, int(pictures.get("hSourceImage", 0)), plain)
			if piece == null:
				continue
			var w := piece.get_width()
			var h := piece.get_height()
			var scale := float(t.get("scale", 1.0))
			if scale > 0 and scale != 1.0:
				piece.resize(maxi(1, int(w * scale)), maxi(1, int(h * scale)), Image.INTERPOLATE_LANCZOS)
			_ahead_lock.lock()
			_ahead_plates[int(sno)] = {"style": t, "image": piece, "w": w, "h": h}
			_ahead_lock.unlock()
			cut += 1
		elif kind == "HorizontalTiledWindowPieces":
			# three pieces side by side, scaled (as _pieces_stylebox does on the main thread)
			var parts: Array[Image] = []
			for k in ["hPieceLeft", "hPieceMiddle", "hPieceRight"]:
				var im := _ahead_region(st, reader, int(pictures.get(k, 0)), plain)
				if im == null:
					break
				im.convert(Image.FORMAT_RGBA8)
				parts.append(im)
			if parts.size() < 3:
				continue
			_ahead_lock.lock()
			_ahead_plates[int(sno)] = {"style": t, "image": _pieces_joined(parts), "left": int(parts[0].get_width() * PIECE_SCALE), "right": int(parts[2].get_width() * PIECE_SCALE)}
			_ahead_lock.unlock()
			cut += 1
	if cut > 0:
		print("ui dialog: read ahead: %d buttons' plates cut and scaled, %d ms" % [cut, Time.get_ticks_msec() - cut_from])
	_ahead_lock.lock()
	_ahead_reader = reader
	_ahead_lock.unlock()
	print("ui dialog: read ahead%s: %d dialogs, %d pictures and %d tiled styles on %d sheets, %d unpacked, %d ms (the frames' index %d, the records %d, the sheets %d); %d lists of texts %d ms" % [
		" (by what the last run used)" if not known.is_empty() else "", seen.size(), handles.size(), tiled.size(), sheets.size(), unpacked,
		Time.get_ticks_msec() - from, frames_ms, records_ms, Time.get_ticks_msec() - from - frames_ms - records_ms, text_lists.size(), texts_ms])


# The pictures (a style's `images`), the tiled styles (its `snos` with "Tiled" in the name) and
# the other dialogs (template_ui, parent_ui) a dialog's record names.
static func _ahead_walk(d: Dictionary, only_names: Array, handles: Dictionary, tiled: Dictionary, named: Dictionary) -> void:
	var root = d.get("root")
	var stack: Array = [d]
	while not stack.is_empty():
		var o = stack.pop_back()
		if o is Array:
			stack.append_array(o)
			continue
		if not (o is Dictionary):
			continue
		for k in o:
			var x = o[k]
			if k is String and k == "images" and x is Dictionary:
				for f in x:
					if x[f] is int or x[f] is float:
						handles[int(x[f])] = true
			elif k is String and k == "snos" and x is Dictionary:
				for f in x:
					if String(f).contains("Tiled") and (x[f] is int or x[f] is float) and int(x[f]) > 0:
						tiled[int(x[f])] = true
			elif k is String and (k == "template_ui" or k == "parent_ui"):
				if (x is int or x is float) and int(x) > 0:
					named[int(x)] = true
			elif k is String and k == "children" and root is Dictionary and is_same(o, root) and not only_names.is_empty():
				for ch in x:
					if ch is Dictionary and String(ch.get("name", "")) in only_names:
						stack.append(ch)
			elif x is Dictionary or x is Array:
				stack.append(x)


# On the worker: a picture's frame cut out of its sheet (the sheet read ahead, or unpacked for
# this cut alone: a sheet only plates are cut of is made no texture, so the list of used
# sheets does not hold it). Null when the reader's index has no such frame. `plain`: the sheet
# unpacked last ({texture SNO: Image}): a sheet in blocks is unpacked once for its plates in a row.
static func _ahead_region(st, reader, handle: int, plain: Dictionary) -> Image:
	var fr: Dictionary = reader.frame(handle) if handle != 0 else {}
	if fr.is_empty():
		return null
	var sheet = plain.get(int(fr.texture))
	if not (sheet is Image):
		_ahead_lock.lock()
		sheet = _ahead_images.get(int(fr.texture))
		_ahead_lock.unlock()
		if not (sheet is Image):
			sheet = Game.picture(st, int(fr.texture))
		if sheet == null:
			return null
		if (sheet as Image).is_compressed():   # a copy: the one in blocks becomes the texture
			sheet = (sheet as Image).duplicate()
			(sheet as Image).decompress()
		plain.clear()
		plain[int(fr.texture)] = sheet
	var uv: Rect2 = fr.uv
	var sz := Vector2((sheet as Image).get_width(), (sheet as Image).get_height())
	var piece: Image = (sheet as Image).get_region(Rect2i(Rect2(uv.position * sz, uv.size * sz)))
	return piece if piece.get_width() > 0 and piece.get_height() > 0 else null


# Three pieces side by side at the middle one's height, scaled by PIECE_SCALE.
static func _pieces_joined(parts: Array[Image]) -> Image:
	var h := parts[1].get_height()
	var w := parts[0].get_width() + parts[1].get_width() + parts[2].get_width()
	var all := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var x := 0
	for im in parts:
		all.blit_rect(im, Rect2i(0, 0, im.get_width(), mini(im.get_height(), h)), Vector2i(x, 0))
		x += im.get_width()
	all.resize(maxi(1, int(w * PIECE_SCALE)), maxi(1, int(h * PIECE_SCALE)), Image.INTERPOLATE_LANCZOS)
	return all


# A record read ahead ({} when there is none); `take`: it is handed over, for the one build.
static func _ahead_record(id: int, take: bool, note := true) -> Dictionary:
	_ahead_lock.lock()
	var d = _ahead_records.get(id)
	if take:
		_ahead_records.erase(id)
	# the next run reads the record ahead again (a dialog a builder that counts built, as the
	# strip of main pages: its record's read was 0.28 s of the strip's build on the main thread)
	if note:
		_ahead_asked[id] = true
	_ahead_lock.unlock()
	return d if d is Dictionary else {}


## The reader read_ahead made, its frames built, once (null when there is none).
static func take_reader():
	_ahead_lock.lock()
	var r = _ahead_reader
	_ahead_reader = null
	_ahead_lock.unlock()
	return r


## The loading picture has left (main thread): what is a texture by now is the list's early part.
static func shown() -> void:
	_ahead_early = _ahead_used.keys()
	_ahead_shown_at = Time.get_ticks_msec()


## On the worker: unpacks the list's late sheets until `budget_usec` is used up (at least one a
## call); true when none is left.
static func read_later(st, budget_usec: int) -> bool:
	var from := Time.get_ticks_usec()
	while true:
		_ahead_lock.lock()
		var tex := int(_ahead_late.pop_back()) if not _ahead_late.is_empty() else 0
		var have: bool = tex > 0 and (_textures.has(tex) or _ahead_images.has(tex))
		_ahead_lock.unlock()
		if tex <= 0:
			return true
		if have:
			continue
		var img: Image = Game.picture(st, tex)
		if img != null:
			_ahead_lock.lock()
			_ahead_images[tex] = img
			_ahead_lock.unlock()
		if Time.get_ticks_usec() - from >= budget_usec:
			break
	_ahead_lock.lock()
	var none := _ahead_late.is_empty()
	_ahead_lock.unlock()
	return none


## On the main thread: the late sheets unpacked so far become textures (an image is not kept
## waiting for a page that may open much later).
static func adopt_later() -> int:
	var got := {}
	_ahead_lock.lock()
	for tex in _ahead_images.keys():
		if _ahead_late_all.has(tex):
			got[tex] = _ahead_images[tex]
			_ahead_images.erase(tex)
	_ahead_lock.unlock()
	for tex in got:
		if sheet_kept(int(tex)) == null:
			keep_sheet(int(tex), Game.sheet_texture(null, int(tex), got[tex]))
	return got.size()


## Writes what the screens asked for so far, for the next run's reading (see read_ahead); may be
## called more than once a run (each time from the file as the run found it). Nothing is
## written before shown().
static func note_used() -> void:
	_ahead_lock.lock()
	var asked: Array = _ahead_asked.keys()
	var path := _ahead_path
	var key := _ahead_for
	var kept: Dictionary = _ahead_kept
	_ahead_lock.unlock()
	if path == "" or key == "" or _ahead_early == null:
		return
	var runs: int = Rules.whole("ui.sheet_list_runs", 5)   # ours (rule ui.sheet_list_runs)
	var boxes: Array = []
	for id in _tiled_boxes:
		if _tiled_boxes[id] != null:
			boxes.append(int(id))
	for x in kept.get("plates", []):
		if not int(x) in boxes:
			boxes.append(int(x))
	var named := {}
	for x in kept.get("records", []):
		named[int(x)] = true
	for x in asked:
		named[int(x)] = true
	var early_now := {}
	for x in _ahead_early:
		early_now[int(x)] = true
	# ours (rule ui.sheet_list_run_seconds): a run counts for the late sheets' ageing only when
	# the game went on that long after the loading picture left
	var long_run: bool = _ahead_shown_at > 0 and Time.get_ticks_msec() - _ahead_shown_at >= 1000 * Rules.whole("ui.sheet_list_run_seconds", 120)
	var aged := aged_list(kept, _ahead_used, early_now, runs, long_run)
	var early: Dictionary = aged.sheets
	var late: Dictionary = aged.late
	var left := int(aged.left)
	var fresh := int(aged.fresh)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"for": key, "form": LIST_FORM, "sheets": early, "late": late, "records": named.keys(), "plates": boxes}))
		f.close()
		print("ui dialog: %d early and %d late sheets (%d new, %d left after %d runs unasked; the late ones %s), %d plates and %d named dialogs noted for the next run's reading ahead" % [early.size(), late.size(), fresh, left, runs, "aged" if long_run else "not aged, a short run", boxes.size(), named.size()])


## The list's two parts after a run (no file, no state: checks/check_sheet_list.gd runs it).
## `kept`: the file as the run found it ("sheets" and "late": sheet -> runs since it was last
## asked for; the keys may be texts, as JSON gives them). `used`: the sheets asked for this run.
## `early_now`: those of them asked for before the loading picture left. A sheet asked for is at
## 0; one not asked for is a run older and leaves at `runs`. A sheet asked for is early when it
## was asked before the picture left or was early already, else late.
## `age_late` false: the run was too short to open the later pages, the late sheets not asked
## for stay as old as they were (the early ones age as ever).
## Gives {sheets, late (sheet -> runs), left (how many left the list), fresh (how many are new)}.
static func aged_list(kept: Dictionary, used: Dictionary, early_now: Dictionary, runs: int, age_late := true) -> Dictionary:
	var was := {"sheets": {}, "late": {}}
	for part in was:
		var d = kept.get(part, {})
		if d is Dictionary:
			for x in d:
				was[part][int(x)] = int(d[x])
	var early := {}
	var late := {}
	var left := 0
	for part in was:
		for x in was[part]:
			if used.has(x):
				continue
			# a late sheet is for a page opened in play: a run too short for that (age_late
			# false) does not make it older
			var idle := int(was[part][x]) + (1 if part == "sheets" or age_late else 0)
			if idle >= runs:
				left += 1
			elif part == "sheets":
				early[x] = idle
			else:
				late[x] = idle
	var fresh := 0
	for u in used:
		var x := int(u)
		if early_now.has(x) or was.sheets.has(x):
			early[x] = 0
		else:
			late[x] = 0
		if not was.sheets.has(x) and not was.late.has(x):
			fresh += 1
	return {"sheets": early, "late": late, "left": left, "fresh": fresh}


## Lets go of what was read ahead and not asked for, and notes what was (note_used).
static func drop_ahead() -> void:
	note_used()
	_ahead_lock.lock()
	var left := _ahead_images.size()
	var records := _ahead_records.size()
	_ahead_images = {}
	_ahead_records = {}
	_ahead_reader = null
	_ahead_plates = {}
	_ahead_late = []
	_ahead_lock.unlock()
	print("ui dialog: read ahead let go: %d sheets and %d records nothing asked for" % [left, records])


# ---- for checks: where a build's time goes ----

# A step's time and count, summed for every UiDialog (a step may lie within another: a label is
# made within "controls made", a sheet is unpacked within a label's making). prof_report prints
# the sums since the last report and clears them. Under a lock: a page is built on the worker.
static var _prof := {}                       # step -> [usec, calls]
static var _prof_lock := Mutex.new()
static func prof(step: String, from_usec: int) -> void:
	var took := Time.get_ticks_usec() - from_usec
	_prof_lock.lock()
	var e: Array = _prof.get(step, [0, 0])
	_prof[step] = [int(e[0]) + took, int(e[1]) + 1]
	_prof_lock.unlock()


static func prof_report(label: String) -> void:
	_prof_lock.lock()
	var steps: Array = _prof.keys()
	var kept: Dictionary = _prof
	_prof = {}
	_prof_lock.unlock()
	steps.sort_custom(func(a, b): return int(kept[a][0]) > int(kept[b][0]))
	var parts: Array = []
	for st in steps:
		parts.append("%s %d ms x%d" % [st, int(kept[st][0]) / 1000, int(kept[st][1])])
	print("ui dialog: %s: %s" % [label, "; ".join(parts)])


# Builds the dialog's root control tree; returns a Control of DESIGN size.
func build(id: int) -> Control:
	_storage_now()
	var prof_1 := Time.get_ticks_usec()
	dialog = _ahead_record(id, true, for_list or _ahead_listed.has(id))
	if dialog.is_empty():
		dialog = ui.dialog(storage, id)
	prof("ui.dialog (the record read)", prof_1)
	dialog_id = id
	var root := Control.new()
	root.name = String(dialog.get("name", "dialog"))
	root.size = DESIGN
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if dialog.is_empty():
		return root
	var prof_14 := Time.get_ticks_usec()
	var c := _make(dialog.root, {})
	prof("controls made (build, all within)", prof_14)
	main = c
	if linked:
		c.visible = true      # the record has many dialogs' roots off at rest (bActive 0): the game turns one on as it opens its screen
	root.add_child(c)
	var prof_15 := Time.get_ticks_usec()
	_place(c, dialog.root, DESIGN)
	prof("layout (build)", prof_15)
	if not storyboards.is_empty():
		player = Storyboards.new(self, storage)
		root.add_child(player)
	return root


# Plays the storyboard of the Storyboard2 control `ctl_name` (the ones the screen's code starts).
func play_storyboard(ctl_name: String) -> bool:
	return player != null and player.play_named(ctl_name)


# Lays the dialog out again in an area of `area` design pixels (e.g. a wider window).
## After a build on the game's worker (see _make): ties the controls' sounds, on the main thread.
func wire_sounds() -> void:
	for w in _unwired:
		if is_instance_valid(w[2]):
			UiSound.wire(storage, int(w[0]), String(w[1]), w[2])
	_unwired.clear()


func relayout(root: Control, area: Vector2) -> void:
	root.size = area
	if main != null:
		var prof_16 := Time.get_ticks_usec()
		_place(main, dialog.root, area)
		prof("layout (relayout)", prof_16)


# ---- the tree ----

# What makes a Blinker swing and turn (see `linked`), its child. It works on its parent's alpha and angle,
# and only while that is seen.
class Blink extends Node:
	var least := 1.0
	var speed := 0.0
	var turn := 0.0
	var _t := 0.0
	var _full := 1.0
	func _init(p_least: float, p_speed: float, p_turn: float) -> void:
		name = "Blink"
		least = clampf(p_least, 0.0, 1.0)
		speed = p_speed
		turn = p_turn
	func _ready() -> void:
		_full = (get_parent() as Control).modulate.a
	func _process(delta: float) -> void:
		var c := get_parent() as Control
		if c == null or not c.is_visible_in_tree():
			return
		_t += delta
		if speed > 0.0 and least < 1.0:
			c.modulate.a = _full * (1.0 - pingpong(_t * speed, 1.0 - least))
		if turn != 0.0:
			c.pivot_offset = c.size / 2.0
			c.rotation_degrees = fmod(_t * turn, 360.0)


# A control and its children; `extra` holds override styles by control name (template instances).
func _make(ctl: Dictionary, extra: Dictionary) -> Control:
	var style := _merged(ctl, extra)
	var name := String(ctl.name)
	var c: Control
	var t := String(style.type)
	var tmpl := _template_of(style, ctl)
	if not tmpl.is_empty():
		# an instance: the template's tree with this control's overrides, named as the instance
		var ov := extra.duplicate()
		for o in ctl.overrides:
			ov[String(o.path)] = o.style
			if linked:
				# pictures the override names as none take the template's away (a tab without
				# a picture in a template whose tab has one): from the record, see _raw_icons
				var none := _zeroed(name, String(o.path))
				if not none.is_empty():
					ov[String(o.path)] = (o.style as Dictionary).duplicate()
					ov[String(o.path)]["_none"] = none
		var inst := tmpl.duplicate(true)
		inst.name = name
		# the instance's own fields (position, size) win over the template root's
		var root_style: Dictionary = inst.style
		for k in style.num:
			root_style.num[k] = style.num[k]
		if linked:
			for part in ["images", "snos", "colors"]:
				for k in style[part]:
					root_style[part][k] = style[part][k]
			if String(style.text) != "":
				root_style.text = style.text
			inst["_from"] = int(style.get("template_hash", 0))   # not instanced a second time
			inst.overrides = []
			inst.children = (inst.children as Array) + (ctl.children as Array)
		c = _make(inst, ov)
		# a template whose root is itself an instance: the inner one's style is the whole one
		if not (linked and c.has_meta("ui_template")):
			c.set_meta("ui_style", _merged(inst, ov))
		c.set_meta("ui_template", String(tmpl.name))
		if linked and (_num(style, "bActive", 1) == 0 or _num(style, "eVisibilityCondition") == 1):
			c.visible = false
		return c
	if t == "Text":
		c = _text(style)
	elif (t == "Button" or t == "RadioButton" or t == "CheckBox") and linked:
		c = _button_linked(style, name, t)
	elif t == "Button" or t == "RadioButton":
		c = _button(style, name)
	else:
		c = Control.new()
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.name = name
	c.set_meta("ui_style", style)
	if OS.get_thread_caller_id() == OS.get_main_thread_id():
		UiSound.wire(storage, dialog_id, name, c)
	else:
		_unwired.append([dialog_id, name, c])   # built on the worker: wire_sounds() on the main thread
	if not nodes.has(name):
		nodes[name] = c
	if hidden.has(name) or t == "Hotkey" or t == "Cutscene" or t == "RadioButtonGroup" or t == "Storyboard2":
		c.visible = false
	if linked and (_num(style, "bActive", 1) == 0 or _num(style, "eVisibilityCondition") == 1):
		c.visible = false
	if linked and (t == "Blinker" or t == "Pip") and _num(style, "bBlinkForever") != 0:
		c.add_child(Blink.new(_num(style, "flBlinkerMinAlpha", 1.0), _num(style, "flBlinkerAlphaSpeed"), _num(style, "flBlinkerRotationSpeed")))
	if t == "Storyboard2" and style.snos.has("snoStoryboard"):
		storyboards.append({"name": name, "control": c, "sno": int(style.snos.snoStoryboard),
			"activate": int(_num(style, "eActivateBehavior")), "finish": int(_num(style, "eFinishBehavior"))})
	_background(c, style)
	var only: bool = not root_only.is_empty() and dialog is Dictionary and is_same(ctl, dialog.get("root"))
	for ch in ctl.children:
		if only and not String(ch.name) in root_only:
			var e := Control.new()
			e.name = String(ch.name)
			e.visible = false
			e.mouse_filter = Control.MOUSE_FILTER_IGNORE
			c.add_child(e)
			continue
		c.add_child(_make(ch, extra))
	return c


func _merged(ctl: Dictionary, extra: Dictionary) -> Dictionary:
	var s: Dictionary = (ctl.style as Dictionary).duplicate(true)
	if linked:
		var had: Dictionary = s.snos.duplicate()
		s = _with_parent(s, 0)
		# a field the control's own style names with no value takes the named style's away
		# (the list title's stack stands on a banner style and has no banner of its own);
		# the native style leaves such a field out, so it is read from the record itself
		if s.snos.size() > had.size():
			for k in _cleared(String(ctl.name)):
				if not had.has(k):
					s.snos.erase(k)
	var ov: Dictionary = extra.get(String(ctl.name), {})
	if not ov.is_empty():
		if linked and int(ov.get("template_ui", -1)) > 0 and not ctl.has("_from"):
			s["template_ui"] = int(ov.template_ui)
			s["template_hash"] = int(ov.template_hash)
		# An override that changes an axis' anchoring replaces that axis' placement: the margins the
		# base wrote for its own anchoring do not carry over (measured on the ActionBar's centred
		# layout: HealthBall's template has left-anchored nLeft 78 / nRight 553, its override is
		# centred with nLeft -388 alone, and stands at the bar's left end only without the 553).
		for axis in [["eHorizontalAnchoring", "nLeft", "nRight"], ["eVerticalAnchoring", "nTop", "nBottom"]]:
			if ov.num.has(axis[0]) and int(ov.num[axis[0]]) != int(s.num.get(axis[0], 0)):
				for k in [axis[1], axis[2]]:
					if not ov.num.has(k):
						s.num.erase(k)
		for part in ["num", "images", "snos", "colors"]:
			for k in ov[part]:
				s[part][k] = ov[part][k]
		for k in ov.get("_none", []):
			if not ov.images.has(k):
				s.images.erase(k)
		if ov.has("_none"):
			s["_none"] = ov._none
		if String(ov.text) != "":
			s.text = ov.text
			s.text_label = ov.text_label
	var p: Dictionary = patch.get(String(ctl.name), {})
	for k in p:
		s.num[k] = p[k]
	return s


# A template in this dialog: by its name hash we cannot tell (docs/11 UI5), so the one whose
# tree holds every override path, else the only template.
func _template_of(style: Dictionary, ctl: Dictionary) -> Dictionary:
	if linked:
		var tu := int(style.get("template_ui", -1))
		var th := int(style.get("template_hash", 0))
		if tu <= 0 or th == 0 or (ctl.has("_from") and int(ctl["_from"]) == th):
			return {}
		for t in _dialog_of(tu).get("templates", []):
			if name_hash(String(t.name)) == th:
				return t
		return {}
	if int(style.get("template_ui", -1)) != int(dialog.get("id", -2)):
		return {}
	var temps: Array = dialog.get("templates", [])
	# hTemplate.szControlName is the name hash of the template (the game's GBID hash: DJB2 from 0
	# over the lower-cased name; measured on ActionBar: Template_HotbarButton 4245263415,
	# Template_SkillSlotFraming 950591360, Template_ActionBar 818107278)
	var want := int(style.get("template_hash", 0))
	if want != 0 and templates_by_hash:
		for t in temps:
			if name_hash(String(t.name)) == want:
				return t
	if temps.size() == 1:
		return temps[0]
	for t in temps:
		var names := {}
		_collect_names(t, names)
		var ok := true
		for o in ctl.overrides:
			if not names.has(String(o.path)):
				ok = false
				break
		if ok and not ctl.overrides.is_empty():
			return t
	return {}


# Another dialog's record, read once (the templates and named styles `linked` follows).
func _dialog_of(id: int) -> Dictionary:
	if id == dialog_id:
		return dialog
	if not _others.has(id):
		_storage_now()
		var prof_2 := Time.get_ticks_usec()
		_others[id] = _ahead_record(id, false)
		if (_others[id] as Dictionary).is_empty():
			_others[id] = ui.dialog(storage, id)
		prof("ui.dialog (the record read)", prof_2)
	return _others[id]


# A style over its named parent style (hParentStyle: the dialog and the style's name hash), the
# parent's own parent first; the control's own fields win.
func _with_parent(s: Dictionary, depth: int) -> Dictionary:
	var pu := int(s.get("parent_ui", -1))
	var ph := int(s.get("parent_hash", 0))
	if pu <= 0 or ph == 0 or depth > 4:
		return s
	var base := {}
	for e in _dialog_of(pu).get("styles", []):
		if name_hash(String(e.name)) == ph:
			base = (e.style as Dictionary).duplicate(true)
			break
	if base.is_empty():
		return s
	base = _with_parent(base, depth + 1)
	for part in ["num", "images", "snos", "colors"]:
		for k in s[part]:
			base[part][k] = s[part][k]
	if String(s.text) != "":
		base.text = s.text
		base.text_label = s.text_label
	if int(s.get("template_ui", -1)) > 0:
		base["template_ui"] = s.template_ui
		base["template_hash"] = s.template_hash
	if String(s.type) != "":
		base.type = s.type
	base["parent_ui"] = -1
	base["parent_hash"] = 0
	# the named styles it stands on, nearest first (for what the native style leaves out: tIcon)
	base["parents"] = [[pu, ph]] + (base.get("parents", []) as Array)
	return base


static func name_hash(s: String) -> int:
	var h := 0
	for b in s.to_lower().to_utf8_buffer():
		h = (h * 33 + b) & 0xFFFFFFFF
	return h


func _collect_names(c: Dictionary, out: Dictionary) -> void:
	out[String(c.name)] = true
	for ch in c.children:
		_collect_names(ch, out)


# The loading screen's tip (LoadingScreen_Default's TipText): one of the game's loading tips
# (string list LoadscreenTips, 4134) at random, each time the screen shows.
# How it is laid out is the dialog record's own (LoadingScreen_Default, 394611):
#   TipsContainer (stack panel)  nWidth 1186, centred (eHorizontalAnchoring 1), at the bottom
#                                (eVerticalAnchoring 2, nBottom 50); its storyboard
#                                LoadingScreenTip_Intro fades it in. No title, no "Tip" label:
#                                the tip's text is the container's only drawn child.
#   TipText (text)               snoTiledStyle TextBackground_BorderedTopBottom (678427): a plate
#                                behind the text with a border along its top and bottom;
#                                snoFont SansSerif (1300), dwFontSize 24; rgbaForeground
#                                179,169,155; bWordWrap; eResizeToFit with nMaxWidth 1400 (the
#                                plate hugs the text, up to 1400 wide); flTextPaddingL/R 40,
#                                T/B 15; nTextLinesBeforeTruncation 4; eTextJustify 2 and
#                                eTextJustifyVertical 2 (centred, as every text here is drawn).
# The tip's markup ({b}, {c_highlight}, {icon:..}) is drawn by rich_text.
# `key` names one tip ("TIP088"), for checks; "" is a random one. Ours, for checks too: the
# environment variable SW_TIP names the tip when the caller does not.
const LOADING_TIPS := 4134
# The storage is not for two threads (game.gd run()): before a read on the main thread the worker's
# job in flight is waited for (Game.wait_worker), so no read here stands beside the worker's.
static func _storage_now() -> void:
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		return
	var loop = Engine.get_main_loop()
	var g = (loop as SceneTree).root.get_node_or_null("Game") if loop is SceneTree else null
	if g != null and bool(g.get("busy")) and g.has_method("wait_worker"):
		g.wait_worker()


# The string lists the tips come from: GlobalUIData.unk_a4d68a1 (the globals' record "ui"), an
# array of UILoadscreenTipData {snoStringlist, arConditions}. A list with no condition always
# counts (LoadscreenTips, 4134); the others need their ConditionDefinition to hold, and all of
# them are season conditions (Season_Active_SeasonNN, Season_Active_Any, Eternal_Only): the
# records tie tips to the season, not to zones or levels. The season is the server's; ours (rule
# loading.tip_conditions): the names of the conditions counted as holding, "Eternal_Only" as our
# heroes are not seasonal.
static var _tip_lists: Array = []
static var _tip_lists_from = null
static func tip_lists(st) -> Array:
	if st == null:
		return [LOADING_TIPS]
	if _tip_lists_from == st:
		return _tip_lists
	var held := {}
	for n in Rules.text("loading.tip_conditions", "Eternal_Only").split(",", false):
		held[n.strip_edges()] = true
	var out := []
	for e in st.toc_entries(GameText.GLOBALS_GROUP):
		if String(e.name) != "ui":
			continue
		var j = JSON.parse_string(st.record_json(int(e.id)))
		if not (j is Dictionary and j.get("ptContent") is Array and (j.ptContent as Array).size() > 0):
			continue
		for t in (j.ptContent[0] as Dictionary).get("unk_a4d68a1", []):
			if not (t is Dictionary and t.get("snoStringlist") is Dictionary):
				continue
			var ok := true
			for c in t.get("arConditions", []):
				if not (c is Dictionary and held.has(String(c.get("name", "")))):
					ok = false
			if ok and int(t.snoStringlist.get("sno", 0)) > 0:
				out.append(int(t.snoStringlist.sno))
	if out.is_empty():
		out = [LOADING_TIPS]
	_tip_lists = out
	_tip_lists_from = st
	return out


func random_tip(label := "TipText", key := "") -> void:
	_storage_now()
	var l = nodes.get(label)
	var all := {}
	for id in tip_lists(storage):
		all.merge(storage.texts(int(id)))
	if not (l is Label) or all.is_empty():
		return
	if key == "":
		key = OS.get_environment("SW_TIP")
	var keys := all.keys()
	var k = key if all.has(key) else keys[randi() % keys.size()]
	# the field wraps (bWordWrap); set again in case a dialog's tip field does not say so
	(l as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rich_text(l as Label, String(all[k]))
	print("loading tip %s (%d tips)" % [k, keys.size()])


# ---- numbers of a dialog's record, for the screens we build by hand ----

# {control name: {field: number}} of a dialog record: every number field under the control of
# that name (its own and its inline styles': dwFontSize, nMaxWidth, flTextPaddingL..). Read once.
static var _record_nums := {}
static func record_nums(st, id: int) -> Dictionary:
	if _record_nums.has(id):
		return _record_nums[id]
	var out := {}
	if st != null and id > 0:
		_storage_now()
		var todo: Array = [[JSON.parse_string(st.record_json(id)), ""]]
		while not todo.is_empty():
			var e: Array = todo.pop_back()
			var o = e[0]
			var nm: String = e[1]
			if o is Dictionary:
				if o.get("szName") is String:
					nm = o.szName
				for k in o:
					var v = o[k]
					if v is Dictionary or v is Array:
						todo.append([v, nm])
					elif nm != "" and (v is float or v is int):
						if not out.has(nm):
							out[nm] = {}
						if not out[nm].has(k):
							out[nm][k] = float(v)
			elif o is Array:
				for v in o:
					todo.append([v, nm])
	_record_nums[id] = out
	return out


## One number of a dialog's record: record_num(storage, 477785, "CharacterName", "dwFontSize", 44).
static func record_num(st, id: int, control: String, field: String, fallback: float) -> float:
	return float(record_nums(st, id).get(control, {}).get(field, fallback))


# ---- texts with markup ----

# Shows `text` (one of the game's strings, with its markup) in the text control `l`: colours,
# bold, italics, underline and icons, by GameText. The Label stays where it is, for the layout,
# the storyboards and the callers that hold it; it draws no text of its own, and a RichTextLabel
# over it (a "ui_piece", sized with it) draws the styled text. opts as GameText's (values, female).
func rich_text(l: Label, text: String, opts := {}) -> void:
	var prof_w := Time.get_ticks_usec()
	rich_text_timed(l, text, opts)
	prof("rich_text", prof_w)


func rich_text_timed(l: Label, text: String, opts := {}) -> void:
	var s: Dictionary = l.get_meta("ui_style", {})
	var o := opts.duplicate()
	if not o.has("colors"):
		o["colors"] = GameText.font_colors(storage)
	var fid := int((s.get("snos", {}) as Dictionary).get("snoFont", 1300))
	var fr := _font_record(fid)
	var fs := l.get_theme_font_size("font_size")
	# an icon's handle is the hash of its name as written (2d_table); its height is the font's
	# size times the font record's flIconHeightScalar times the tag's own scale (HYPOTHESIS:
	# SansSerif 0.65, "{icon:Marker_Healer, 2.0}" at size 24 is 31 pixels high)
	o["icon"] = func(n: String): return image(GameText.token_hash(n, false))
	o["icon_height"] = fs * float(fr.get("flIconHeightScalar", 1.0))
	var r: RichTextLabel = l.get_meta("rich") if l.has_meta("rich") else null
	if r == null:
		r = RichTextLabel.new()
		r.name = "Rich"
		r.set_meta("ui_piece", true)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.scroll_active = false
		r.clip_contents = true
		var base := l.get_theme_font("font")
		var bold := _font_style(fr, "snoBoldStyle")
		var italic := _font_style(fr, "snoItalicStyle")
		var both := _font_style(fr, "snoBoldItalicStyle")
		if bold == null and base != null:
			var fv := FontVariation.new()   # no bold style in the record: the font made heavier
			fv.base_font = base
			fv.variation_embolden = float(fr.get("flBoldWeight", 0.5))   # HYPOTHESIS: the same unit
			bold = fv
		if italic == null and base != null:
			var fv := FontVariation.new()   # no italic style in the record: the font slanted
			fv.base_font = base
			fv.variation_transform = Transform2D(Vector2(1, 0), Vector2(Rules.num("text.italic_slant", 0.2), 1), Vector2.ZERO)   # ours (rule text.italic_slant): the slant
			italic = fv
		for pair in [["normal_font", base], ["bold_font", bold], ["italics_font", italic], ["bold_italics_font", both if both != null else bold]]:
			if pair[1] != null:
				r.add_theme_font_override(pair[0], pair[1])
		for k in ["normal_font_size", "bold_font_size", "italics_font_size", "bold_italics_font_size"]:
			r.add_theme_font_size_override(k, fs)
		if l.get_theme_constant("outline_size") > 0:
			r.add_theme_constant_override("outline_size", l.get_theme_constant("outline_size"))
			r.add_theme_color_override("font_outline_color", l.get_theme_color("font_outline_color"))
		var sb := l.get_theme_stylebox("normal")   # the text's padding (see _text)
		r.add_theme_stylebox_override("normal", sb if sb != null else StyleBoxEmpty.new())
		l.add_child(r)
		l.set_meta("rich", r)
		# a text that resizes to fit and has no anchoring of its own stays centred in its parent
		# (HYPOTHESIS: TipText has neither nWidth nor eHorizontalAnchoring, and its container is
		# centred on the screen; a tip narrower or wider than the container stays in the middle)
		if s.has("num") and _num(s, "eResizeToFit") != 0 and not s.num.has("eHorizontalAnchoring"):
			s.num["eHorizontalAnchoring"] = 1
	# the text's colour: rgbaTextColor, else the control's rgbaForeground, else as the Label's
	var cols: Dictionary = s.get("colors", {})
	r.add_theme_color_override("default_color", cols.get("rgbaTextColor", cols.get("rgbaForeground", l.get_theme_color("font_color"))))
	r.autowrap_mode = l.autowrap_mode
	r.horizontal_alignment = l.horizontal_alignment
	r.vertical_alignment = l.vertical_alignment
	l.text = ""
	l.set_meta("rich_pieces", GameText.parse(text, o))
	l.set_meta("rich_icon_height", float(o.icon_height))
	GameText.fill(r, text, o)
	r.size = l.size


# A font's record (FontDefinition): its bold and italic styles, its icons' height.
var _font_records := {}
func _font_record(id: int) -> Dictionary:
	if not _font_records.has(id):
		_storage_now()
		var prof_3 := Time.get_ticks_usec()
		var j = JSON.parse_string(storage.record_json(id)) if id > 0 else null
		prof("record_json and its parse", prof_3)
		_font_records[id] = j if j is Dictionary else {}
	return _font_records[id]


func _font_style(fr: Dictionary, key: String) -> Font:
	var v = fr.get(key)
	var id := int(v.get("sno", 0)) if v is Dictionary else 0
	return font(id) if id > 0 else null


# The size of a text shown by rich_text: measured with the pieces' own fonts and icons. A text
# that resizes to fit (eResizeToFit) may be as wide as its nMaxWidth and hugs its longest line;
# it shows at most nTextLinesBeforeTruncation lines.
func _rich_size(l: Label, max_w: float) -> Vector2:
	var s: Dictionary = l.get_meta("ui_style", {})
	var r: RichTextLabel = l.get_meta("rich")
	var fit: bool = s.has("num") and _num(s, "eResizeToFit") != 0
	var limit := max_w
	if fit and _num(s, "nMaxWidth") > 0:
		limit = _num(s, "nMaxWidth")
	var sb := r.get_theme_stylebox("normal")
	var pad := Vector2(sb.get_margin(SIDE_LEFT) + sb.get_margin(SIDE_RIGHT), sb.get_margin(SIDE_TOP) + sb.get_margin(SIDE_BOTTOM)) if sb != null else Vector2.ZERO
	var fs := r.get_theme_font_size("normal_font_size")
	var wrap: bool = l.autowrap_mode != TextServer.AUTOWRAP_OFF and limit > 0
	var tp := TextParagraph.new()
	tp.width = limit - pad.x if wrap else -1.0
	tp.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	var bold := 0
	var italic := 0
	var icon_h := float(l.get_meta("rich_icon_height", 0.0))
	var n := 0
	for p in l.get_meta("rich_pieces", []):
		match String(p.t):
			"open":
				if p.tag == "b": bold += 1
				elif p.tag == "i": italic += 1
			"close":
				if p.tag == "b": bold = maxi(bold - 1, 0)
				elif p.tag == "i": italic = maxi(italic - 1, 0)
			"text":
				var key := "bold_italics_font" if bold > 0 and italic > 0 else ("bold_font" if bold > 0 else ("italics_font" if italic > 0 else "normal_font"))
				tp.add_string(String(p.s), r.get_theme_font(key), fs)
			"icon":
				var tex := image(GameText.token_hash(String(p.name), false))
				if tex != null:
					var ih := maxf(1.0, roundf(icon_h * float(p.scale))) if icon_h > 0 else float(tex.get_height())
					n += 1
					tp.add_object(n, Vector2(ih * tex.get_width() / maxf(tex.get_height(), 1.0), ih), INLINE_ALIGNMENT_CENTER)
	var lines := maxi(tp.get_line_count(), 1)
	var shown := lines
	var most := int(_num(s, "nTextLinesBeforeTruncation")) if s.has("num") else 0
	if most > 0:
		shown = mini(lines, most)
	var h := 0.0
	var w := 0.0
	for i in shown:
		h += tp.get_line_size(i).y + r.get_theme_constant("line_separation")
		w = maxf(w, tp.get_line_width(i))
	# cut lines are clipped from the bottom, not from both ends
	r.vertical_alignment = VERTICAL_ALIGNMENT_TOP if shown < lines else l.vertical_alignment
	var width := ceilf(w) + Rules.whole("text.box_slack", 4) + pad.x   # ours (rule text.box_slack): room so a rounded width never wraps
	if wrap and not (fit or lines == 1):
		width = limit
	return Vector2(minf(width, limit) if limit > 0 else width, ceilf(h) + Rules.whole("text.box_slack", 4) + pad.y)


# A template of this dialog by its root control's name, built as a control tree (e.g. one entry
# of a list the game fills at run time). Lay it out with relayout after adding it.
func instance_template(template_name: String, new_name := "", from_dialog := 0) -> Control:
	for t in (_dialog_of(from_dialog) if from_dialog > 0 else dialog).get("templates", []):
		if String(t.name) == template_name:
			var d: Dictionary = (t as Dictionary).duplicate(true)
			if new_name != "":
				d.name = new_name
			var prof_t := Time.get_ticks_usec()
			var made := _make(d, {})
			prof("controls made (a template, all within)", prof_t)
			return made
	return null


# A text's size: one line when it fits in `max_w` (or wrapping is off), else wrapped at `max_w`.
func label_size(l: Label, max_w: float) -> Vector2:
	if l.has_meta("rich"):
		if l.text != "":
			# a caller wrote a plain text into a control that shows a styled one: shown the same way
			rich_text(l, l.text)
		return _rich_size(l, max_w)
	var f := l.get_theme_font("font")
	var fs := l.get_theme_font_size("font_size")
	if f == null or l.text == "":
		return Vector2.ZERO
	var shown := l.text.to_upper() if l.uppercase else l.text
	var one := f.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var sb := l.get_theme_stylebox("normal")   # the text's padding (see _text)
	var pad := Vector2(sb.get_margin(SIDE_LEFT) + sb.get_margin(SIDE_RIGHT), sb.get_margin(SIDE_TOP) + sb.get_margin(SIDE_BOTTOM)) if sb != null else Vector2.ZERO
	if l.autowrap_mode == TextServer.AUTOWRAP_OFF or max_w <= 0 or one.x + pad.x <= max_w:
		return Vector2(ceilf(one.x) + Rules.whole("text.box_slack", 4), ceilf(f.get_height(fs)) + Rules.whole("text.line_slack", 2)) + pad
	# the lines counted from the font with the label's own breaking (word smart): the label's
	# count right after a resize was the one of its earlier width, and a long loading tip lost
	# its last line
	var tp := TextParagraph.new()
	tp.width = max_w - pad.x
	tp.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	tp.add_string(shown, f, fs)
	var lines := maxi(tp.get_line_count(), 1)
	l.size = Vector2(max_w, l.size.y)
	# the line height from the font itself: a label not yet in the tree gives its default font's
	# (23 for 32), and the text came out a line short
	return Vector2(max_w, ceilf(lines * (ceilf(f.get_height(fs)) + l.get_theme_constant("line_spacing"))) + Rules.whole("text.box_slack", 4) + pad.y)


# ---- layout ----

func _num(style: Dictionary, k: String, def := 0.0) -> float:
	return float(style.num.get(k, def))


# Places `c` in a parent of size `area`; returns the size it took. Stack panels place children
# along their axis.
func _place(c: Control, ctl: Dictionary, area: Vector2, origin := Vector2.ZERO) -> Vector2:
	if grows and not _placing:
		_placing = true
		_sized.clear()
		var at := _place(c, ctl, area, origin)
		_placing = false
		return at
	var s: Dictionary = c.get_meta("ui_style")
	var ha := int(_num(s, "eHorizontalAnchoring"))
	var va := int(_num(s, "eVerticalAnchoring"))
	var l := _num(s, "nLeft"); var t := _num(s, "nTop"); var r := _num(s, "nRight"); var b := _num(s, "nBottom")
	var w := _num(s, "nWidth", -1); var h := _num(s, "nHeight", -1)
	if ha == 3: w = area.x - l - r
	if va == 3: h = area.y - t - b
	var content := Vector2.ZERO
	if points.has(String(c.name)):
		w = 0.01
		h = 0.01
	if w <= 0 or h <= 0:
		content = _content_size(c, s, Vector2(w if w > 0 else area.x, h if h > 0 else area.y))
	if w <= 0: w = content.x
	if h <= 0: h = content.y
	if grows and _holds_all(c, s):
		# its words wrap in the width it is going to have, not in the one its stretched children leave it (the journal's row: nMinWidth
		# and nMaxWidth 470, its texts across all of it, so 45 wide by them: a letter a line, and a plate 2000 high under the whole list)
		var wide := w
		if ha != 3:
			wide = maxf(w, minf(_num(s, "nMinWidth", 0), maxf(area.x - l - r, w) if area.x - l - r > 0.0 else INF))
			if _num(s, "nMaxWidth") > 0.0: wide = minf(wide, _num(s, "nMaxWidth"))
		var all := _content_size(c, s, Vector2(wide, h))
		if ha != 3: w = maxf(w, all.x)
		if va != 3: h = maxf(h, all.y)
	elif grows and c is Label:
		var all := _text_fit(c, s, Vector2(w, h), area if area.x > 0.0 else DESIGN)
		if ha != 3: w = all.x
		if va != 3: h = all.y
	if linked:
		if ha != 3 or va != 3:
			var f := _fit(c, s, Vector2(w, h))
			if ha != 3: w = f.x
			if va != 3: h = f.y
		# the least width does not push a control out of its parent (HYPOTHESIS: a section
		# title's stack has nMinWidth 580 and stands in headers 400 and 300 wide without
		# reaching past them in the game's pictures)
		var least := _num(s, "nMinWidth", 0)
		if area.x - l - r > 0.0:
			least = minf(least, maxf(area.x - l - r, w))
		w = maxf(w, least)
		h = maxf(h, _num(s, "nMinHeight", 0))
	else:
		# the least size holds for every window, not only the linked ones (the legend of a panel,
		# ButtonLegend's PanelLegend: nMinWidth 767, nMinHeight 60, stood 32 high and its buttons
		# on the screen's edge); the width as above, not past the parent's room
		var least_w := _num(s, "nMinWidth", 0)
		if area.x - l - r > 0.0:
			least_w = minf(least_w, maxf(area.x - l - r, w))
		w = maxf(w, least_w)
		h = maxf(h, _num(s, "nMinHeight", 0))
	if not (c is Label):
		if ha != 3 and _num(s, "nMaxWidth") > 0.0:
			w = minf(w, _num(s, "nMaxWidth"))
		if va != 3 and _num(s, "nMaxHeight") > 0.0:
			h = minf(h, _num(s, "nMaxHeight"))
	var x := l
	var y := t
	match ha:
		# centred: offset by nLeft; nRight counts only when nLeft is not set (the ActionBar's
		# centred ManaBall has nLeft 388 and a leftover nRight 444, and mirrors HealthBall's -388)
		# (`linked`: by nLeft alone: the wardrobe's effects-and-pets row is centred with a leftover
		# nRight 40, and stands in line with the rows above only without it)
		1: x = (area.x - w) / 2.0 + (l if (centre_by_left or linked) else (l if l != 0.0 else -r))
		2: x = area.x - r - w
	match va:
		# (`linked`: an nBottom larger than the whole room is a leftover too, it would put the control outside its parent: the class's
		# picture of the profile's card, 125 high in a room of 125, nBottom 191)
		# centred: the game offsets by nTop alone when nBottom is negative (the title splash's water
		# windows: nTop 385, nBottom -1800 put the water line where the picture has it)
		# (`linked`: a window that is as high as what it encloses has no room to move it in, and its nBottom is a leftover:
		# the tip's title, nHeight 48 and nBottom 47 in Header_BG, stood above its red band and under the tip's icon)
		1: y = (area.y - h) / 2.0 + t - (0.0 if linked and (h >= area.y and _encloses(c.get_parent()) or area.y > 0.0 and h > 0.0 and b >= area.y) else maxf(b, 0.0))
		2: y = area.y - b - h
	c.position = origin + Vector2(x, y)
	if linked and c is Button and int(_num(s, "eResizeToFit")) == 0:
		_hold_button(c, w, h)
	c.size = Vector2(maxf(w, 0), maxf(h, 0))
	if linked:
		var turn := _num(s, "flRotation")
		if turn != 0.0 and not (c.get_meta("sb_base", {}) as Dictionary).has("rotation"):
			c.pivot_offset = c.size / 2.0
			c.rotation_degrees = turn
		if c is Label or c is Button:
			_shrink(c, s)
	_layout_children(c, s)
	return c.size


# A button with a size of its own in the record (eResizeToFit 0) keeps it: the engine's button grows with its text, its
# picture and the margins of its plates. Only one that would grow is touched.
func _hold_button(b: Button, w: float, h: float) -> void:
	var least := b.get_combined_minimum_size()
	if least.x <= w + 0.5 and least.y <= h + 0.5:
		return
	b.clip_text = true
	b.expand_icon = b.icon != null
	least = b.get_combined_minimum_size()
	if least.x <= w + 0.5 and least.y <= h + 0.5:
		return
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		if not b.has_theme_stylebox_override(st):
			continue
		var sb := b.get_theme_stylebox(st)
		for pair in [[SIDE_LEFT, SIDE_RIGHT, least.x - w], [SIDE_TOP, SIDE_BOTTOM, least.y - h]]:
			var both := maxf(sb.get_margin(pair[0]), 0.0) + maxf(sb.get_margin(pair[1]), 0.0)
			if float(pair[2]) > 0.0 and both > 0.0:
				var keep := maxf(both - float(pair[2]), 0.0) / both
				sb.set_content_margin(pair[0], maxf(sb.get_margin(pair[0]), 0.0) * keep)
				sb.set_content_margin(pair[1], maxf(sb.get_margin(pair[1]), 0.0) * keep)


# A text that does not fit its control gets a smaller font (bShrinkToFit, nFontSizeFallback; see `linked`).
func _shrink(c: Control, s: Dictionary) -> void:
	var least := int(_num(s, "nFontSizeFallback"))
	var by_steps := _num(s, "bShrinkToFit") != 0
	if not by_steps and least <= 0:
		return
	# the size to start from: the one somebody gave it, not the one set here before
	var full := c.get_theme_font_size("font_size")
	var had: Array = c.get_meta("ui_shrunk", [])
	if had.size() == 2 and int(had[1]) == full:
		full = int(had[0])
	if least <= 0:
		least = maxi(1, roundi(full * Rules.num("text.shrink_least", 0.5)))
	least = mini(least, full)
	var px := full
	if not _text_fits(c, full):
		if by_steps:
			px = least
			var most := full - 1
			while px < most:                     # the largest that fits
				var mid := (px + most + 1) / 2
				if _text_fits(c, mid):
					px = mid
				else:
					most = mid - 1
		else:
			px = least
	if px != full or not had.is_empty():
		_font_px(c, px)
		c.set_meta("ui_shrunk", [full, px])


func _font_px(c: Control, px: int) -> void:
	if c.get_theme_font_size("font_size") != px:
		c.add_theme_font_size_override("font_size", px)
	if c.has_meta("rich"):
		var r: RichTextLabel = c.get_meta("rich")
		if r.get_theme_font_size("normal_font_size") != px:
			for k in ["normal_font_size", "bold_font_size", "italics_font_size", "bold_italics_font_size"]:
				r.add_theme_font_size_override(k, px)


# Whether the text of a label or a button fits it at the font size `px`. Leaves that size on it.
func _text_fits(c: Control, px: int) -> bool:
	_font_px(c, px)
	var at := c.size
	var need := Vector2.ZERO
	if c is Label:
		var wraps: bool = (c as Label).autowrap_mode != TextServer.AUTOWRAP_OFF
		need = label_size(c as Label, at.x if wraps else 0.0)
		c.size = at                                  # (label_size sets a width to count the lines)
		need -= Vector2(Rules.whole("text.box_slack", 4), 0)
		if not wraps:
			return need.x <= at.x + 0.5
		need.y -= Rules.whole("text.box_slack", 4)
		return need.x <= at.x + 0.5 and need.y <= at.y + 0.5
	var b := c as Button
	if b.text == "":
		return true
	var sb := b.get_theme_stylebox("normal")
	need.x = b.get_theme_font("font").get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	return need.x + (sb.get_margin(SIDE_LEFT) + sb.get_margin(SIDE_RIGHT) if sb != null else 0.0) <= at.x + 0.5


# Whether a control takes its height from its children (bEncloseChildren, no nHeight of its own).
func _encloses(c: Node) -> bool:
	if c == null or not c.has_meta("ui_style"):
		return false
	var s: Dictionary = c.get_meta("ui_style")
	return _num(s, "bEncloseChildren") != 0 and _num(s, "nHeight", -1) <= 0 and int(_num(s, "eVerticalAnchoring")) != 3


func _layout_children(c: Control, s: Dictionary) -> void:
	var kids: Array = []
	for k in c.get_children():
		if k is Control and k.has_meta("ui_style") and not k.has_meta("ui_piece"):
			kids.append(k)
	if _num(s, "bReverseOrder") != 0:
		kids.reverse()
	if linked and String(s.type) == "WrapPanel":
		_wrap(c, s, kids, c.size.x, true)
	elif String(s.type) in ["StackPanel", "WrapPanel"]:
		var horiz := _num(s, "bHorizontal") != 0
		var gap := _num(s, "nStackSpacing")
		var at := _num(s, "tMargins.flLeft") if horiz else _num(s, "tMargins.flTop")
		# the room the children marked to fill it share (see `linked`)
		var fill := 0.0
		if linked:
			var fillers := 0
			var used := at + (_num(s, "tMargins.flRight") if horiz else _num(s, "tMargins.flBottom"))
			var shown := 0
			for k: Control in kids:
				if not k.visible:
					continue
				shown += 1
				var ks: Dictionary = k.get_meta("ui_style")
				if _num(ks, "unk_52796f5") == 1:
					fillers += 1
				else:
					used += _own(ks, "nWidth" if horiz else "nHeight", k)
				used += _along(ks, horiz, _own(ks, "nWidth" if horiz else "nHeight", k))
			used += gap * maxi(shown - 1, 0)
			if fillers > 0:
				fill = maxf(((c.size.x if horiz else c.size.y) - used) / fillers, 0.0)
		# across the stack its children stand inside its margins too (see `linked`: the bottom
		# bar's buttons, bottom-anchored in a stack with top and bottom margins)
		var cross_a := 0.0
		var cross_b := 0.0
		if linked:
			cross_a = _num(s, "tMargins.flTop") if horiz else _num(s, "tMargins.flLeft")
			cross_b = _num(s, "tMargins.flBottom") if horiz else _num(s, "tMargins.flRight")
		for k: Control in kids:
			if not k.visible:
				continue
			var ks: Dictionary = k.get_meta("ui_style")
			var filler := linked and _num(ks, "unk_52796f5") == 1
			if horiz:
				var sz := _place(k, {}, Vector2(fill if filler else _own(ks, "nWidth", k), c.size.y - cross_a - cross_b))
				k.position.y += cross_a
				if filler:
					k.size.x = fill
					sz.x = fill
					_layout_children(k, ks)
				k.position.x = at + _num(ks, "nLeft")
				at += sz.x + gap + _along(ks, true, sz.x)
			else:
				var sz := _place(k, {}, Vector2(c.size.x - cross_a - cross_b, fill if filler else _own(ks, "nHeight", k)))
				k.position.x += cross_a
				if filler:
					k.size.y = fill
					sz.y = fill
					_layout_children(k, ks)
				k.position.y = at + _num(ks, "nTop")
				at += sz.y + gap + _along(ks, false, sz.y)
		if int(_num(s, "eLayoutBehavior")) == 1 and fill == 0.0:
			var left := (c.size.x - _num(s, "tMargins.flRight") if horiz else c.size.y - _num(s, "tMargins.flBottom")) - (at - gap)
			if left > 0.5:
				for k: Control in kids:
					if k.visible:
						k.position += Vector2(left, 0) if horiz else Vector2(0, left)
	else:
		for k: Control in kids:
			_place(k, {}, c.size)
	for k in c.get_children():
		if k.has_meta("ui_piece"):
			k.size = c.size
			# told again: a piece sized before it came into the tree, and given the same size
			# now, is not told by itself, and a tiled plate stayed at no size (the loading tip's)
			k.resized.emit()


# A wrap panel's rows (see `linked`): places the shown children when `put`, returns the size taken.
func _wrap(c: Control, s: Dictionary, kids: Array, width: float, put: bool) -> Vector2:
	var hs := _num(s, "nHorizontalSpacing")
	var vs := _num(s, "nVerticalSpacing")
	var x := 0.0
	var y := 0.0
	var row := 0.0
	var widest := 0.0
	for k: Control in kids:
		if not k.visible:
			continue
		var ks: Dictionary = k.get_meta("ui_style")
		var sz := Vector2(_own(ks, "nWidth", k), _own(ks, "nHeight", k))
		if x > 0.0 and x + sz.x > width + 0.5:
			x = 0.0
			y += row + vs
			row = 0.0
		if put:
			_place(k, {}, sz)
			k.position = Vector2(x, y)
		x += sz.x + hs
		row = maxf(row, sz.y)
		widest = maxf(widest, x - hs)
	return Vector2(widest, y + row)


# A button that hugs its text (see `linked`): the size its record's n* fields give way to.
func _fit(k: Control, ks: Dictionary, size: Vector2) -> Vector2:
	if not linked or not (k is Button):
		return size
	var fit := int(_num(ks, "eResizeToFit"))
	if fit == 0:
		return size
	var need := (k as Button).get_combined_minimum_size()
	if fit == 1 or fit == 2:
		size.x = need.x
		if _num(ks, "nMaxWidth", 0) > 0:
			size.x = minf(size.x, _num(ks, "nMaxWidth"))
	if (fit == 1 or fit == 3) and _num(ks, "nHeight", -1) <= 0:
		size.y = need.y
	return size


# Whether a control grows with its children (see `grows`).
func _holds_all(c: Control, s: Dictionary) -> bool:
	return not c is Label and (not c is Button and String(s.type) == "StackPanel" or _num(s, "bEncloseChildren") != 0)


# A child's size by its record, or its content's where that is larger (see `grows`), no more than its most.
func _grown(k: Control, ks: Dictionary, size: Vector2, room: Vector2) -> Vector2:
	if grows and k is Label:
		return _text_fit(k, ks, size, room)
	if not grows or not _holds_all(k, ks):
		return size
	size = size.max(_content_size(k, ks, room))
	if _num(ks, "nMaxWidth") > 0.0:
		size.x = minf(size.x, _num(ks, "nMaxWidth"))
	if _num(ks, "nMaxHeight") > 0.0:
		size.y = minf(size.y, _num(ks, "nMaxHeight"))
	return size


# A text that fits itself to its words (eResizeToFit, read as a button's in _fit: 1 both ways, 2 the width, 3 the height), no wider
# than its nMaxWidth and its room.
func _text_fit(l: Label, s: Dictionary, size: Vector2, room: Vector2) -> Vector2:
	var fit := int(_num(s, "eResizeToFit"))
	if fit == 0:
		return size
	var most := size.x if fit == 3 else room.x
	if fit != 3 and _num(s, "nMaxWidth") > 0.0:
		most = minf(most, _num(s, "nMaxWidth")) if most > 0.0 else _num(s, "nMaxWidth")
	var need := label_size(l, most)
	return Vector2(size.x if fit == 3 else need.x, size.y if fit == 2 else need.y)


# What a stack child's margins add to its extent along an axis. HYPOTHESIS: a near-anchored child's
# negative far margin that would take back its whole extent is no margin: in 96 children it is
# exactly minus the size (the clock over the minimap: nWidth 125, nRight -125), the place of the
# far edge told from the near one. With it the next children would stand on the same place. A child
# that tells its near edge too (SkillStack: nLeft 66, nWidth 65, nRight -131) has its whole place
# in the two, and the sum of the three, 0, leaves the next child its own.
func _along(ks: Dictionary, horiz: bool, extent: float) -> float:
	var near := _num(ks, "nLeft" if horiz else "nTop")
	var far := _num(ks, "nRight" if horiz else "nBottom")
	if near == 0.0 and far < 0.0 and -far >= extent and int(_num(ks, "eHorizontalAnchoring" if horiz else "eVerticalAnchoring")) == 0:
		far = 0.0
	return near + far


# A stack child's own extent along the axis (its n* size, else its content).
func _own(ks: Dictionary, key: String, k: Control) -> float:
	var v := _num(ks, key, -1)
	var least := _num(ks, "nMinWidth" if key == "nWidth" else "nMinHeight", 0) if linked else 0.0
	if linked and k is Button and int(_num(ks, "eResizeToFit")) != 0:
		var f := _fit(k, ks, Vector2(_num(ks, "nWidth", -1), _num(ks, "nHeight", -1)))
		v = f.x if key == "nWidth" else f.y
	if v > 0:
		if grows:
			var g := _grown(k, ks, Vector2(v, v), DESIGN)
			v = g.x if key == "nWidth" else g.y
		return maxf(v, least)
	var cs := _content_size(k, ks, DESIGN)
	return maxf(cs.x if key == "nWidth" else cs.y, least)


# The size a control needs: text and buttons by their text, stack panels by their children,
# others by their visible children's extents.
func _content_size(c: Control, s: Dictionary, room: Vector2) -> Vector2:
	if not _placing:
		return _content_of(c, s, room)
	var key := [c.get_instance_id(), room]
	if not _sized.has(key):
		_sized[key] = _content_of(c, s, room)
	return _sized[key]


# What of its parent's width a child across all of it has for its words (with `grows`: a line that wraps is two lines high).
func _room_of(ks: Dictionary, room: Vector2) -> Vector2:
	if not grows or room.x <= 0.0:
		return room
	var x := room.x
	if int(_num(ks, "eHorizontalAnchoring")) == 3:
		x = maxf(1.0, x - _num(ks, "nLeft") - _num(ks, "nRight"))
	if _num(ks, "nMaxWidth") > 0.0:
		x = minf(x, _num(ks, "nMaxWidth"))
	return Vector2(x, room.y)


# (With `grows` every level asks for the sizes of all below it, more than once: each is worked out once in a layout.)
var _placing := false
var _sized := {}
func _content_of(c: Control, s: Dictionary, room: Vector2) -> Vector2:
	if c is Label:
		return label_size(c as Label, room.x)
	var least := Vector2.ZERO
	if c is Button:
		least = (c as Button).get_combined_minimum_size()
		if not grows or _num(s, "bEncloseChildren") == 0:
			return least
	var kids: Array = []
	for k in c.get_children():
		if k is Control and k.has_meta("ui_style") and not k.has_meta("ui_piece") and k.visible:
			kids.append(k)
	if kids.is_empty():
		return least
	if linked and String(s.type) == "WrapPanel":
		return _wrap(c, s, kids, room.x, false)
	if String(s.type) in ["StackPanel", "WrapPanel"]:
		var horiz := _num(s, "bHorizontal") != 0
		var gap := _num(s, "nStackSpacing")
		var total := Vector2.ZERO
		for k: Control in kids:
			var ks: Dictionary = k.get_meta("ui_style")
			var own := _room_of(ks, room)
			var kw := _num(ks, "nWidth", -1)
			var kh := _num(ks, "nHeight", -1)
			var cs := Vector2(kw, kh)
			if kw <= 0 or kh <= 0:
				var inner := _content_size(k, ks, Vector2(kw if kw > 0 else own.x, kh if kh > 0 else room.y))
				if kw <= 0: cs.x = inner.x
				if kh <= 0: cs.y = inner.y
			cs = _grown(k, ks, cs, own)
			if linked:
				cs = _fit(k, ks, cs)
				cs = cs.max(Vector2(_num(ks, "nMinWidth", 0), _num(ks, "nMinHeight", 0)))
			cs += Vector2(_along(ks, true, cs.x), _along(ks, false, cs.y))
			if horiz:
				total.x += cs.x + gap
				total.y = maxf(total.y, cs.y)
			else:
				total.y += cs.y + gap
				total.x = maxf(total.x, cs.x)
		if horiz:
			total.x -= gap
		else:
			total.y -= gap
		total += Vector2(_num(s, "tMargins.flLeft") + _num(s, "tMargins.flRight"), _num(s, "tMargins.flTop") + _num(s, "tMargins.flBottom"))
		return total.max(Vector2.ZERO)
	# a window: the largest of its children (their n* size, else their own content)
	var m := least
	for k: Control in kids:
		var ks: Dictionary = k.get_meta("ui_style")
		var own := _room_of(ks, room)
		var kw := _num(ks, "nWidth", -1)
		var kh := _num(ks, "nHeight", -1)
		if kw <= 0 or kh <= 0:
			var inner := _content_size(k, ks, Vector2(kw if kw > 0 else own.x, kh if kh > 0 else room.y))
			if kw <= 0: kw = inner.x
			if kh <= 0: kh = inner.y
		if grows:
			var g := _grown(k, ks, Vector2(kw, kh), own)
			kw = g.x
			kh = g.y
		if linked:
			var f := _fit(k, ks, Vector2(kw, kh))
			kw = maxf(f.x, _num(ks, "nMinWidth", 0))
			kh = maxf(f.y, _num(ks, "nMinHeight", 0))
			# a stretched child takes its parent's size: it does not make the parent larger
			if int(_num(ks, "eHorizontalAnchoring")) == 3:
				kw = -_num(ks, "nLeft")
			if int(_num(ks, "eVerticalAnchoring")) == 3:
				kh = -_num(ks, "nTop")
		# a child anchored to the far edge keeps its margin from that edge (see `linked`)
		var far_x := linked and int(_num(ks, "eHorizontalAnchoring")) == 2
		var far_y := linked and int(_num(ks, "eVerticalAnchoring")) == 2
		m.x = maxf(m.x, kw + _num(ks, "nRight" if far_x else "nLeft"))
		m.y = maxf(m.y, kh + _num(ks, "nBottom" if far_y else "nTop"))
	return m


# ---- drawing ----

func _background(c: Control, s: Dictionary) -> void:
	var prof_w := Time.get_ticks_usec()
	_background_timed(c, s)
	prof("_background (plates and pictures)", prof_w)


func _background_timed(c: Control, s: Dictionary) -> void:
	var alpha := _num(s, "dwAlpha", 255) / 255.0
	if s.snos.has("snoTiledStyle"):
		var p := _tiled_piece(int(s.snos.snoTiledStyle))
		if p != null:
			p.modulate.a = alpha
			if s.colors.has("rgbaTint"):
				p.modulate = s.colors.rgbaTint * Color(1, 1, 1, alpha)
			# a text's plate lies behind its text (a child is drawn over its parent otherwise)
			p.show_behind_parent = c is Label
			c.add_child(p)
			c.move_child(p, 0)
	if s.images.has("hImageFrame") and not (c is Button):
		var tex := image(int(s.images.hImageFrame))
		if tex != null:
			var tr := TextureRect.new()
			tr.texture = tex
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_SCALE
			tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tr.modulate.a = alpha
			if s.colors.has("rgbaTint"):
				tr.modulate = s.colors.rgbaTint * Color(1, 1, 1, alpha)
			if linked:
				tr.flip_h = _num(s, "bMirrorX") != 0
				tr.flip_v = _num(s, "bMirrorY") != 0
				if int(_num(s, "eImageFitType", -1)) in [2, 5, 6]:
					tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.set_meta("ui_piece", true)
			c.add_child(tr)
			c.move_child(tr, 0)


# An atlas frame as a texture, or null.
func image(handle: int) -> Texture2D:
	if handle == 0:
		return null
	# (the index is in memory: the worker is waited for only where a file is read, _table_frame and _texture. Waited for here
	# too, a sheet long there held the picture for 1.1 s as the tracked quest's entry was made.)
	var prof_6 := Time.get_ticks_usec()
	var f: Dictionary = ui.frame(handle)
	prof("ui.frame", prof_6)
	if f.is_empty():
		f = _table_frame(handle)
	if f.is_empty():
		missing_images += 1
		return null
	var base := _texture(int(f.texture))
	if base == null:
		return null
	var at := AtlasTexture.new()
	at.atlas = base
	var uv: Rect2 = f.uv
	var sz := Vector2(base.get_width(), base.get_height())
	at.region = Rect2(uv.position * sz, uv.size * sz)
	return at


# A frame the module's index does not hold, by the game's own table of images
# (base/misc/2d_table.dat: 0xBBCC0005, then 12 bytes per image: handle, texture, frame). The
# index goes by the hImageHandle written in each texture's frames, and a texture of one picture
# writes 0 there (2DUI_TextBackground_BorderedTopBottom, 678429: the loading tip's plate), so
# its handle is known to the table alone. The frame's place is the texture record's ptFrame.
static var _image_table = null   # handle -> [texture, frame]
static var _frame_lists := {}           # texture SNO -> its ptFrame
func _table_frame(handle: int) -> Dictionary:
	_storage_now()
	if _image_table == null:
		_image_table = {}
		var prof_7 := Time.get_ticks_usec()
		var b: PackedByteArray = storage.read("base/misc/2d_table.dat")
		prof("the table of images read", prof_7)
		if b.size() >= 4 and b.decode_u32(0) == 0xBBCC0005:
			for o in range(4, b.size() - 11, 12):
				var h := b.decode_u32(o)
				if not _image_table.has(h):
					_image_table[h] = [b.decode_s32(o + 4), b.decode_s32(o + 8)]
	var e = _image_table.get(handle & 0xFFFFFFFF)
	if e == null:
		return {}
	var tex := int(e[0])
	if not _frame_lists.has(tex):
		var prof_4 := Time.get_ticks_usec()
		var j = JSON.parse_string(storage.record_json(tex))
		prof("record_json and its parse", prof_4)
		_frame_lists[tex] = j.get("ptFrame", []) if j is Dictionary and j.get("ptFrame") is Array else []
	var frames: Array = _frame_lists[tex]
	var i := int(e[1])
	if i < 0 or i >= frames.size():
		return {}
	var fr: Dictionary = frames[i]
	var u0 := float(fr.get("flU0", 0.0))
	var v0 := float(fr.get("flV0", 0.0))
	return {"texture": tex, "frame": i, "uv": Rect2(u0, v0, float(fr.get("flU1", 1.0)) - u0, float(fr.get("flV1", 1.0)) - v0)}


## The list of sheets is asked by the main thread and by the worker (a page is built there), so
## each look into it and each change of it is under the lock.
static func sheet_kept(id: int) -> Texture2D:
	_ahead_lock.lock()
	var tex: Texture2D = _textures.get(id)
	_ahead_lock.unlock()
	return tex


static func keep_sheet(id: int, tex: Texture2D) -> void:
	_ahead_lock.lock()
	_textures[id] = tex
	_ahead_lock.unlock()


func _texture(id: int) -> Texture2D:
	_ahead_lock.lock()
	if for_list or (dialog is Dictionary and _ahead_listed.has(int(dialog.get("id", 0)))):
		_ahead_used[id] = true   # for the list of sheets the next run reads ahead (note_used)
	_sheet_asked[id] = Time.get_ticks_msec()
	var known := _textures.has(id)
	var held: Texture2D = _textures.get(id)
	if not known and _sheets_gone.has(id):
		sheets_again += 1
	_ahead_lock.unlock()
	if known:
		return held
	_storage_now()
	# a sheet unpacked ahead on the worker (read_ahead) is made a texture here, on this thread
	_ahead_lock.lock()
	var ahead = _ahead_images.get(id)
	_ahead_images.erase(id)
	_ahead_lock.unlock()
	if ahead is Image:
		var prof_a := Time.get_ticks_usec()
		held = Game.sheet_texture(null, id, ahead)
		keep_sheet(id, held)
		prof("a sheet unpacked ahead made a texture", prof_a)
		return held
	var prof_8 := Time.get_ticks_usec()
	var tex: Texture2D = Game.sheet_texture(storage, id)   # in the game's blocks, one for all windows
	prof("a sheet read and made a texture", prof_8)
	keep_sheet(id, tex)
	return tex


func font(id: int) -> Font:
	if _fonts.has(id):
		return _fonts[id]
	_storage_now()
	var prof_10 := Time.get_ticks_usec()
	var bytes: PackedByteArray = ui.font(storage, id)
	prof("ui.font", prof_10)
	var f: FontFile = null
	if not bytes.is_empty():
		f = FontFile.new()
		f.data = bytes
	_fonts[id] = f
	return f


func _apply_font(c: Control, s: Dictionary, def_size := 20) -> void:
	var prof_w := Time.get_ticks_usec()
	_apply_font_timed(c, s, def_size)
	prof("_apply_font", prof_w)


func _apply_font_timed(c: Control, s: Dictionary, def_size := 20) -> void:
	var f := font(int(s.snos.get("snoFont", 1300)))
	if f != null:
		c.add_theme_font_override("font", f)
	c.add_theme_font_size_override("font_size", int(_num(s, "dwFontSize", def_size)))


func _text(s: Dictionary) -> Label:
	var prof_w := Time.get_ticks_usec()
	var got: Label = _text_timed(s)
	prof("_text (a label made)", prof_w)
	return got


func _text_timed(s: Dictionary) -> Label:
	var l := Label.new()
	l.text = _plain(String(s.text))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if _num(s, "bWordWrap") != 0 else TextServer.AUTOWRAP_OFF
	# the layout sizes texts itself (label_size): a wrapped label's own minimum would keep the height
	# of an earlier, narrower width
	l.clip_text = true
	# the text's own padding inside its control (flTextPaddingL/T/R/B): without it a wrapped text's
	# height was a tight fit and its last line was clipped (the loading tips)
	var pad := [_num(s, "flTextPaddingL"), _num(s, "flTextPaddingT"), _num(s, "flTextPaddingR"), _num(s, "flTextPaddingB")]
	if pad.max() > 0:
		var sb := StyleBoxEmpty.new()
		sb.content_margin_left = pad[0]
		sb.content_margin_top = pad[1]
		sb.content_margin_right = pad[2]
		sb.content_margin_bottom = pad[3]
		l.add_theme_stylebox_override("normal", sb)
	_apply_font(l, s)
	match int(_num(s, "eTextJustifyVertical")):
		1: l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		3: l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	l.add_theme_color_override("font_color", s.colors.get("rgbaTextColor", Color(0.86, 0.82, 0.74)))
	if linked:
		if s.colors.has("rgbaForeground"):
			l.add_theme_color_override("font_color", s.colors.rgbaForeground)
		l.uppercase = _num(s, "bTextAllCaps") != 0
		match int(_num(s, "eTextJustify")):
			0, 1: l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			3: l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		if _num(s, "nOutlineStrength") > 0:
			l.add_theme_constant_override("outline_size", int(_num(s, "nOutlineStrength")))
			l.add_theme_color_override("font_outline_color", Color.BLACK)
		if _num(s, "bUseDropShadow") != 0:
			l.add_theme_color_override("font_shadow_color", s.colors.get("rgbaDropShadow", Color.BLACK))
	return l


# Markup (docs/11 UI6, game_text.gd): a Label or a Button draws one style, so colour, bold,
# underline and icon tags are dropped; value slots ("{s1}") and the |4 |5 forms stay as written,
# for the callers that fill them in. A text with its styles drawn: rich_text.
static func _plain(t: String) -> String:
	return GameText.plain(t, {"keep_slots": true})


func _button(s: Dictionary, name: String) -> Button:
	var prof_w := Time.get_ticks_usec()
	var got: Button = _button_timed(s, name)
	prof("_button (a button made)", prof_w)
	return got


func _button_timed(s: Dictionary, name: String) -> Button:
	var b := Button.new()
	b.text = _plain(String(s.text))
	b.focus_mode = Control.FOCUS_NONE
	_apply_font(b, s, 24)
	b.add_theme_color_override("font_color", Color(0.86, 0.82, 0.74))
	b.add_theme_color_override("font_hover_color", Color(1, 0.95, 0.85))
	if s.images.has("hImageFrame"):
		var normal := image(int(s.images.hImageFrame))
		var over := image(int(s.images.get("hImageFrameMouseOver", s.images.hImageFrame)))
		var pressed := image(int(s.images.get("hImageFramePressed", s.images.hImageFrame)))
		for st in [["normal", normal], ["hover", over], ["pressed", pressed], ["hover_pressed", pressed], ["focus", normal]]:
			if st[1] != null:
				var sb := StyleBoxTexture.new()
				sb.texture = st[1]
				b.add_theme_stylebox_override(st[0], sb)
	elif s.snos.has("snoBtnTiledStyleNormal"):
		pass
	else:
		# buttons whose look is a parent style in StyleButtons (not followed): a plain dark frame
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.36, 0.05, 0.05, 0.95)
		sb.border_color = Color(0.62, 0.16, 0.13)
		sb.set_border_width_all(2)
		sb.content_margin_left = 18
		sb.content_margin_right = 18
		sb.content_margin_top = 6
		sb.content_margin_bottom = 6
		b.add_theme_stylebox_override("normal", sb)
		var sh := sb.duplicate()
		sh.border_color = Color(0.85, 0.3, 0.22)
		sh.bg_color = Color(0.45, 0.07, 0.06, 0.95)
		b.add_theme_stylebox_override("hover", sh)
		b.add_theme_stylebox_override("pressed", sh)
	b.pressed.connect(func():
		if on_click.is_valid():
			on_click.call(name, b))
	return b


# A button with `linked` on: each state's look from its tiled style or image, the text's colours,
# the text's padding as the look's inner margin (flTextPadding*), so the button hugs its text
# (eResizeToFit). A radio button is a toggle whose "Selected" states are its pressed look; a state
# the record does not name is drawn empty (the unselected tab of the top bar).
func _button_linked(s: Dictionary, name: String, type: String) -> Button:
	var prof_w := Time.get_ticks_usec()
	var got: Button = _button_linked_timed(s, name, type)
	prof("_button_linked", prof_w)
	return got


func _button_linked_timed(s: Dictionary, name: String, type: String) -> Button:
	var b := Button.new()
	var text := _plain(String(s.text))
	b.text = text.to_upper() if _num(s, "bTextAllCaps") != 0 else text
	b.focus_mode = Control.FOCUS_NONE
	var radio := type != "Button"
	b.toggle_mode = radio
	_apply_font(b, s, 24)
	var states := {
		"normal": ["snoBtnTiledStyleNormal", "hImageFrame"],
		"hover": ["snoBtnTiledStyleMouseOver", "hImageFrameMouseOver"],
		"pressed": ["snoBtnTiledStyleSelectedNormal", "hRadioButtonImageFrame"] if radio else ["snoBtnTiledStylePressed", "hImageFramePressed"],
		"hover_pressed": ["snoBtnTiledStyleSelectedMouseOver", "hRadioButtonImageFrameMouseOver"] if radio else ["snoBtnTiledStylePressed", "hImageFramePressed"],
		"disabled": ["snoBtnTiledStyleDisabled", "hImageFrameDisable"],
	}
	if type == "CheckBox" and (s.snos.has("snoTiledStyleUncheckedNormal") or (text == "" and s.images.has("hImageFrameUncheckedNormal"))):
		for st in [["normal", "UncheckedNormal"], ["hover", "UncheckedMouseOver"], ["pressed", "CheckedNormal"], ["hover_pressed", "CheckedMouseOver"], ["disabled", "UncheckedDisabled"]]:
			states[st[0]] = ["snoTiledStyle" + st[1], "hImageFrame" + st[1]]
	var pad := [_num(s, "flTextPaddingL"), _num(s, "flTextPaddingT"), _num(s, "flTextPaddingR"), _num(s, "flTextPaddingB")]
	var push := Vector2(_num(s, "nButtonPressHorizontal"), _num(s, "nButtonPressVertical"))
	var normal: StyleBox = null
	for st in states:
		var sb: StyleBox = null
		if s.snos.has(states[st][0]):
			sb = tiled_stylebox(int(s.snos[states[st][0]]))
		if sb == null and s.images.has(states[st][1]):
			var tex := image(int(s.images[states[st][1]]))
			if tex != null:
				sb = StyleBoxTexture.new()
				(sb as StyleBoxTexture).texture = tex
		if sb == null:
			sb = normal.duplicate() if normal != null and not radio else StyleBoxEmpty.new()
		sb.content_margin_left = pad[0]
		sb.content_margin_top = pad[1]
		sb.content_margin_right = pad[2]
		sb.content_margin_bottom = pad[3]
		if st == "normal":
			normal = sb
		elif push != Vector2.ZERO and (st == "hover_pressed" or (st == "pressed" and not radio)):
			sb.content_margin_left += push.x
			sb.content_margin_right -= push.x
			sb.content_margin_top += push.y
			sb.content_margin_bottom -= push.y
		if st == "disabled" and s.colors.has("rgbaButtonDisabledColor") and sb is StyleBoxTexture:
			(sb as StyleBoxTexture).modulate_color *= s.colors.rgbaButtonDisabledColor
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var fg: Color = s.colors.get("rgbaForeground", Color(0.86, 0.82, 0.74))
	var hi: Color = s.colors.get("rgbaForegroundHighlight", fg)
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", hi)
	b.add_theme_color_override("font_focus_color", fg)
	b.add_theme_color_override("font_pressed_color", s.colors.get("rgbaForegroundSelectedPushed", s.colors.get("rgbaForegroundPushed", hi)) if radio else s.colors.get("rgbaForegroundPushed", fg))
	b.add_theme_color_override("font_hover_pressed_color", s.colors.get("rgbaForegroundPushedHighlight", hi))
	b.add_theme_color_override("font_disabled_color", s.colors.get("rgbaForegroundDisabled", fg.darkened(0.5)))
	# the tab's own picture beside its text (hImageFrameIcon*: the top bar's wardrobe and stable)
	for k in ["hImageFrameIcon", "hImageFrameIconSelected"]:
		if s.images.has(k) and b.icon == null:
			b.icon = image(int(s.images[k]))
			if b.icon != null:
				# the record names the picture for the selected states alone: unselected it is
				# drawn as dim as the text is (HYPOTHESIS, from the game's pictures)
				var lit: Color = s.colors.get("rgbaForegroundSelectedPushed", hi)
				var dim := clampf(fg.v / maxf(lit.v, 0.01), 0.0, 1.0)
				b.add_theme_color_override("icon_normal_color", Color(dim, dim, dim))
				b.add_theme_color_override("icon_hover_color", Color(1, 1, 1))
				# as wide as the record's nButtonIconWidth (the native style leaves the tIcon
				# fields out: from the record itself), else half its pixels as other pictures;
				# not expanding, so a button that hugs its text has room for it too
				var iw := _num(s, "nButtonIconWidth", 0)
				if iw <= 0:
					iw = float(_raw_icon(name, s).get("nButtonIconWidth", 0))
				if iw <= 0:
					iw = b.icon.get_width() * PIECE_SCALE
				b.add_theme_constant_override("icon_max_width", int(iw))
				b.add_theme_constant_override("h_separation", 0)
	# the button's picture in its middle (the record's tIcon: the close button's cross, a
	# stepper's arrow), which the native style leaves out: read from the record itself
	# (not where the instance names its pictures as none: `_none`, see _make)
	if b.icon == null and not ("hImageFrameIcon" in (s.get("_none", []) as Array)):
		var ic := _raw_icon(name, s)
		var tex: Texture2D = image(int(ic.get("hImageFrameIcon", 0))) if not ic.is_empty() else null
		if tex != null:
			var pic := TextureRect.new()
			pic.name = "Icon"
			pic.set_meta("ui_keep", true)
			pic.texture = tex
			pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var w := float(ic.get("nButtonIconWidth", tex.get_width()))
			var h := float(ic.get("nButtonIconHeight", tex.get_height()))
			pic.set_anchors_preset(Control.PRESET_CENTER)
			pic.offset_left = -w / 2.0 + float(ic.get("flButtonIconOffsetX", 0))
			pic.offset_right = w / 2.0 + float(ic.get("flButtonIconOffsetX", 0))
			pic.offset_top = -h / 2.0 + float(ic.get("flButtonIconOffsetY", 0))
			pic.offset_bottom = h / 2.0 + float(ic.get("flButtonIconOffsetY", 0))
			# its look in each of the button's states; one the record leaves out is as the nearest it has
			var face := func(fields: Array) -> Texture2D:
				for f in fields:
					var got: Texture2D = image(int(ic.get("hImageFrameIcon" + f, 0))) if int(ic.get("hImageFrameIcon" + f, 0)) != 0 else null
					if got != null:
						return got
				return tex
			var faces := {BaseButton.DRAW_NORMAL: tex, BaseButton.DRAW_HOVER: face.call(["MouseOver"]), BaseButton.DRAW_DISABLED: face.call(["Disable"]),
				BaseButton.DRAW_PRESSED: face.call(["Selected"] if radio else ["Pressed"]),
				BaseButton.DRAW_HOVER_PRESSED: face.call(["MouseOverSelected", "Selected"] if radio else ["Pressed"])}
			pic.set_meta("faces", faces)      # (a window that gives the button a picture of its own changes them here)
			b.draw.connect(func(): pic.texture = faces[b.get_draw_mode()])
			b.add_child(pic)
	if _num(s, "bButtonIsEnabled", 1) == 0:
		b.disabled = true
	b.pressed.connect(func():
		if on_click.is_valid():
			on_click.call(name, b))
	return b


# The tIcon fields of a button (see `linked`): the control's own (by its name, in the dialogs
# followed so far), else its named parent style's. {} when it has none.
func _raw_icon(name: String, s: Dictionary) -> Dictionary:
	var ids: Array = [int(dialog.get("id", 0))] + _others.keys()
	for id in ids:
		var own: Dictionary = (_raw_icons(int(id)).controls as Dictionary).get(name, {})
		if not own.is_empty():
			return own
	for pr in s.get("parents", []):
		var f: Dictionary = (_raw_icons(int(pr[0])).styles as Dictionary).get(int(pr[1]), {})
		if not f.is_empty():
			return f
	return {}


# The picture fields (hImage*) an instance's override of the control at `path` names as none
# (handle 0), in the dialogs followed so far; the native style leaves such fields out.
func _zeroed(instance: String, path: String) -> Array:
	var ids: Array = [int(dialog.get("id", 0))] + _others.keys()
	for id in ids:
		var z: Dictionary = _raw_icons(int(id)).get("zeroed", {})
		if z.has(instance + "/" + path):
			return z[instance + "/" + path]
	return []


# The record fields (sno*) a control's own style names with no value (see _merged), in the
# dialogs followed so far.
func _cleared(name: String) -> Array:
	var ids: Array = [int(dialog.get("id", 0))] + _others.keys()
	for id in ids:
		var c: Dictionary = _raw_icons(int(id)).get("cleared", {})
		if c.has(name):
			return c[name]
	return []


# A dialog record's icons: {"controls": name -> fields, "styles": style key -> fields}, the
# fields being the image handles and the picture's size and offset.
func _raw_icons(id: int) -> Dictionary:
	if _icons.has(id):
		return _icons[id]
	var out := {"controls": {}, "styles": {}, "cleared": {}, "zeroed": {}}
	_icons[id] = out
	if id <= 0:
		return out
	_storage_now()
	var prof_5 := Time.get_ticks_usec()
	var text: String = storage.record_json(id)
	prof("record_json (raw icons)", prof_5)
	var rec = JSON.parse_string(text) if text != "" else null
	if not (rec is Dictionary):
		return out
	for e in rec.get("ptStyles", []):
		if e is Dictionary:
			var f := _icon_fields(e.get("ptStyle", []))
			if not f.is_empty():
				out.styles[int(e.get("nKey", 0))] = f
	var todo: Array = [rec]
	while not todo.is_empty():
		var o = todo.pop_back()
		if o is Array:
			todo.append_array(o)
		elif o is Dictionary:
			if o.has("szName") and o.get("ptTemplateInstanceConfig") is Array:
				for cfg in o.ptTemplateInstanceConfig:
					for e in (cfg.get("tStyleOverrides", []) if cfg is Dictionary else []):
						if not (e is Dictionary):
							continue
						var none := []
						_none_images(e.get("tStyle"), none)
						if not none.is_empty():
							out.zeroed[String(o.szName) + "/" + String(e.get("szPathToControl", ""))] = none
			if o.has("szName") and o.has("ptInlineStyle"):
				for st in (o.ptInlineStyle if o.ptInlineStyle is Array else []):
					var w = st.get("hOptionalUIWindowStyleFields") if st is Dictionary else null
					for k in (w if w is Dictionary else {}):
						if String(k).begins_with("sno") and w[k] is Dictionary and w[k].has("value") and w[k].value == null:
							if not out.cleared.has(String(o.szName)):
								out.cleared[String(o.szName)] = []
							out.cleared[String(o.szName)].append(String(k))
				var f := _icon_fields(o.ptInlineStyle)
				if not f.is_empty() and not out.controls.has(String(o.szName)):
					out.controls[String(o.szName)] = f
			elif o.has("szPathToControl") and o.has("tStyle"):
				var f := _icon_fields(o.tStyle)
				if not f.is_empty() and not out.controls.has(String(o.szPathToControl)):
					out.controls[String(o.szPathToControl)] = f
			for v in o.values():
				if v is Array or v is Dictionary:
					todo.append(v)
	return out


# Gathers the hImage* fields of a raw style that are named with handle 0.
func _none_images(o, out: Array) -> void:
	if o is Array:
		for v in o:
			_none_images(v, out)
	elif o is Dictionary:
		for k in o:
			var v = o[k]
			if String(k).begins_with("hImage") and v is Dictionary and v.get("value") is Dictionary:
				if int(v.value.get("hImageHandle", -1)) == 0:
					out.append(String(k))
			elif v is Array or v is Dictionary:
				_none_images(v, out)


func _icon_fields(styles) -> Dictionary:
	var out := {}
	for st in (styles if styles is Array else []):
		var ic = st.get("tIcon", {}).get("hOptionalUIControlIconFields", {}) if st is Dictionary else {}
		for k in (ic if ic is Dictionary else {}):
			var v = ic[k]
			if v is Dictionary:
				v = v.get("value")
				if v is Dictionary:
					v = v.get("hImageHandle", 0)
			if v is float or v is int:
				out[k] = v
	return out if int(out.get("hImageFrameIcon", 0)) != 0 else {}


# A tiled style (group 103) as a control that fills its parent.
func _tiled_piece(id: int) -> Control:
	var prof_w := Time.get_ticks_usec()
	var got: Control = _tiled_piece_timed(id)
	prof("_tiled_piece", prof_w)
	return got


func _tiled_piece_timed(id: int) -> Control:
	if not _tiled.has(id):
		_storage_now()
		var prof_11 := Time.get_ticks_usec()
		_tiled[id] = ui.tiled_style(storage, id)
		prof("ui.tiled_style", prof_11)
	var t: Dictionary = _tiled[id]
	if t.is_empty():
		return null
	var scale := float(t.get("scale", 1.0))
	var im: Dictionary = t.images
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.set_meta("ui_piece", true)
	match String(t.type):
		"NSlice":
			var tex := image(int(im.get("hSourceImage", 0)))
			if tex == null:
				return null
			var np := NinePatchRect.new()
			np.texture = tex
			var a: Array = t.arrays.get("slices_a", [])
			var bb: Array = t.arrays.get("slices_b", [])
			var tw := tex.get_width(); var th := tex.get_height()
			var axes := slice_axes(a, bb)
			a = axes[0]
			bb = axes[1]
			if a.size() >= 2:
				np.patch_margin_left = clampi(int(a[0]), 0, tw)
				np.patch_margin_right = clampi(tw - int(a[1]), 0, tw)
			if bb.size() >= 2:
				np.patch_margin_top = clampi(int(bb[0]), 0, th)
				np.patch_margin_bottom = clampi(th - int(bb[1]), 0, th)
			np.axis_stretch_horizontal = NinePatchRect.AXIS_STRETCH_MODE_TILE_FIT if int(t.num.get("fTileHorizontalBorders", 0)) else NinePatchRect.AXIS_STRETCH_MODE_STRETCH
			np.axis_stretch_vertical = NinePatchRect.AXIS_STRETCH_MODE_TILE_FIT if int(t.num.get("fTileVerticalBorders", 0)) else NinePatchRect.AXIS_STRETCH_MODE_STRETCH
			np.mouse_filter = Control.MOUSE_FILTER_IGNORE
			np.scale = Vector2(scale, scale)
			var cuts := [np.patch_margin_left, np.patch_margin_top, np.patch_margin_right, np.patch_margin_bottom]
			holder.resized.connect(func(): _plate_sized(np, cuts, holder.size, scale, t.num))
			holder.add_child(np)
		"TiledWindowPieces", "WindowPieces":
			holder.add_child(_pieces(im, scale, t.get("num", {})))
		"VertTiledWindowPieces", "HorizontalTiledWindowPieces":
			var mid := image(int(im.get("hPieceMiddle", 0)))
			if mid == null:
				return null
			var tr := TextureRect.new()
			tr.texture = mid
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_SCALE
			tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tr.set_anchors_preset(Control.PRESET_FULL_RECT)
			holder.add_child(tr)
		_:
			return null
	return holder


# Stands an NSlice plate at `size` of its control. A NinePatchRect is never smaller than its corners together (the notices'
# 787949: 400 and 424 px at 0.9, on a text of 358 x 90, stood as a black square of 742 behind it). One with less room, HYPOTHESIS
# both: a plate that is tiled, or cut along one axis (eSliceStyle 1, 2), shows its corners from the outer edges in; a stretched
# one (shades, all tile flags 0) is drawn smaller whole, as cut it would have a seam in its middle.
static func _plate_sized(np: NinePatchRect, cuts: Array, size: Vector2, scale: float, num: Dictionary) -> void:
	var room := size / maxf(scale, 0.01)
	var fit := Vector2(minf(1.0, room.x / maxf(cuts[0] + cuts[2], 1.0)), minf(1.0, room.y / maxf(cuts[1] + cuts[3], 1.0)))
	var whole := int(num.get("eSliceStyle", 0)) == 0 and not ["fTileCenter", "fTileHorizontalBorders", "fTileVerticalBorders"].any(func(k): return int(num.get(k, 0)) != 0)
	var k := maxf(minf(fit.x, fit.y), 0.01) if whole else 1.0
	if whole:
		fit = Vector2.ONE
	np.patch_margin_left = int(cuts[0] * fit.x)
	np.patch_margin_right = int(cuts[2] * fit.x)
	np.patch_margin_top = int(cuts[1] * fit.y)
	np.patch_margin_bottom = int(cuts[3] * fit.y)
	np.scale = Vector2(scale, scale) * k
	np.size = room / k


# A button state's look from a tiled style (StyleButtons' snoBtnTiledStyle*): an NSlice image
# drawn at its flImageScale, as a StyleBoxTexture. Null for other kinds.
# The picture is read back, cut, scaled and made a texture once a style (_tiled_boxes); every
# call gets a box of its own over that texture, with the same margins (a caller may change its
# box: a button sets its text's padding in it).
static var prof_made_here := 0               # for the log: boxes cut on the main thread, not ahead
static var _tiled_boxes := {}                # tiled style -> the box first made of it (or null)
func tiled_stylebox(id: int) -> StyleBoxTexture:
	if not _tiled_boxes.has(id):
		var prof_13 := Time.get_ticks_usec()
		_tiled_boxes[id] = _tiled_stylebox_made(id)
		prof("a tiled box made (cut, scaled)", prof_13)
	var kept: StyleBoxTexture = _tiled_boxes[id]
	return kept.duplicate() as StyleBoxTexture if kept != null else null


func _tiled_stylebox_made(id: int) -> StyleBoxTexture:
	if not _tiled.has(id):
		var prof_12 := Time.get_ticks_usec()
		_tiled[id] = ui.tiled_style(storage, id)
		prof("ui.tiled_style", prof_12)
	var t: Dictionary = _tiled[id]
	# cut and scaled ahead on the worker (read_ahead), or here
	_ahead_lock.lock()
	var ahead = _ahead_plates.get(id)
	_ahead_plates.erase(id)
	_ahead_lock.unlock()
	if not t.is_empty() and String(t.type) == "HorizontalTiledWindowPieces":
		if ahead is Dictionary and ahead.has("left"):
			var joined := StyleBoxTexture.new()
			joined.texture = ImageTexture.create_from_image(ahead.image)
			joined.texture_margin_left = int(ahead.left)
			joined.texture_margin_right = int(ahead.right)
			return joined
		prof_made_here += 1
		return _pieces_stylebox(t)
	if t.is_empty() or String(t.type) != "NSlice":
		return null
	if not (ahead is Dictionary):
		prof_made_here += 1
	var img: Image = null
	var w := 0
	var h := 0
	if ahead is Dictionary:
		img = ahead.image
		w = int(ahead.w)
		h = int(ahead.h)
	else:
		var tex := image(int(t.images.get("hSourceImage", 0)))
		if tex == null:
			return null
		img = Game.pixels(tex)   # a sheet in blocks is unpacked before the cut
		w = img.get_width()
		h = img.get_height()
	var scale := float(t.get("scale", 1.0))
	var a: Array = t.arrays.get("slices_a", [])
	var bb: Array = t.arrays.get("slices_b", [])
	var axes := slice_axes(a, bb)
	a = axes[0]
	bb = axes[1]
	var m := [0, 0, 0, 0]
	if a.size() >= 2:
		m[0] = clampi(int(a[0]), 0, w); m[2] = clampi(w - int(a[1]), 0, w)
	if bb.size() >= 2:
		m[1] = clampi(int(bb[0]), 0, h); m[3] = clampi(h - int(bb[1]), 0, h)
	if scale > 0 and scale != 1.0:
		if not (ahead is Dictionary):
			img.resize(maxi(1, int(w * scale)), maxi(1, int(h * scale)), Image.INTERPOLATE_LANCZOS)
		for i in 4:
			m[i] = int(m[i] * scale)
	var sb := StyleBoxTexture.new()
	sb.texture = ImageTexture.create_from_image(img)
	sb.texture_margin_left = m[0]; sb.texture_margin_top = m[1]
	sb.texture_margin_right = m[2]; sb.texture_margin_bottom = m[3]
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT if int(t.num.get("fTileHorizontalBorders", 0)) else StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	return sb


# A tiled style of three pieces in a row (hPieceLeft, hPieceMiddle, hPieceRight: the top bar's
# chosen tab) as one style box: the ends keep their width, the middle stretches. The pieces are
# drawn at half their pixels, as the other pictures of the windows are (PIECE_SCALE).
func _pieces_stylebox(t: Dictionary) -> StyleBoxTexture:
	var parts: Array[Image] = []
	for k in ["hPieceLeft", "hPieceMiddle", "hPieceRight"]:
		var tex := image(int(t.images.get(k, 0)))
		if tex == null:
			return null
		var im: Image = Game.pixels(tex)
		parts.append(im)
	var left := int(parts[0].get_width() * PIECE_SCALE)
	var right := int(parts[2].get_width() * PIECE_SCALE)
	var all := _pieces_joined(parts)
	var sb := StyleBoxTexture.new()
	sb.texture = ImageTexture.create_from_image(all)
	sb.texture_margin_left = left
	sb.texture_margin_right = right
	return sb


# An NSlice style's two cut arrays as [x cuts, y cuts]. The record has the rows first, then the columns: of the 300 styles whose
# picture is known it fits all but one (2381101, a picture of 32 x 32 with cuts for a wide one), the other order fails in 222; and
# those cut along one axis say it too: eSliceStyle 1 (rows) has the first array alone, 2 (columns) the second alone.
static func slice_axes(rows: Array, columns: Array) -> Array:
	return [columns, rows]


# A picture drawn over its control: once, or in copies of `piece` (its size at the style's scale)
# along the axis `across` or `down` says, taking the length evenly (their number rounded,
# HYPOTHESIS: as the slices' TILE_FIT).
class Tiles extends Control:
	const MOST := 1000            # copies at most
	var tex: Texture2D
	var piece := Vector2.ONE
	var across := false
	var down := false

	func _draw() -> void:
		var n := Vector2i.ONE
		if across:
			n.x = clampi(roundi(size.x / maxf(piece.x, 1.0)), 1, MOST)
		if down:
			n.y = clampi(roundi(size.y / maxf(piece.y, 1.0)), 1, MOST)
		var step := size / Vector2(n)
		for y in n.y:
			for x in n.x:
				draw_texture_rect(tex, Rect2(Vector2(x, y) * step, step), false)


# Corners, borders and background, laid out when the holder is resized. `num`: the style's flags
# fTileHorizontalBorders (the top and the bottom one), fTileVerticalBorders; a border not
# tiled is stretched. The background is stretched whatever fTileBackground says: repeated, 479145
# (a frame in one small picture) became a grid and the banners 815126 to 815260 ribbed, so what
# the flag means there is not known.
func _pieces(im: Dictionary, scale: float, num := {}) -> Control:
	var box := Control.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	var tex := {}
	for k in ["hBackground", "hLeftBorder", "hTopBorder", "hRightBorder", "hBottomBorder", "hCornerFrames0", "hCornerFrames1", "hCornerFrames2", "hCornerFrames3"]:
		var t := image(int(im.get(k, 0)))
		if t == null:
			continue
		var tr := Tiles.new()
		tr.tex = t
		tr.piece = t.get_size() * scale
		tr.across = k in ["hTopBorder", "hBottomBorder"] and int(num.get("fTileHorizontalBorders", 0)) != 0
		tr.down = k in ["hLeftBorder", "hRightBorder"] and int(num.get("fTileVerticalBorders", 0)) != 0
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(tr)
		tex[k] = tr
	box.resized.connect(func():
		var sz := box.size
		var c0: Vector2 = (tex["hCornerFrames0"].tex.get_size() * scale) if tex.has("hCornerFrames0") else Vector2.ZERO
		if tex.has("hBackground"):
			tex.hBackground.position = c0 * 0.5
			tex.hBackground.size = sz - c0
		var corners := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
		for i in 4:
			var k := "hCornerFrames%d" % i
			if tex.has(k):
				var cs: Vector2 = tex[k].tex.get_size() * scale
				tex[k].size = cs
				tex[k].position = (sz - cs) * corners[i]
		if tex.has("hTopBorder"):
			var th: float = tex.hTopBorder.tex.get_height() * scale
			tex.hTopBorder.position = Vector2(c0.x, 0); tex.hTopBorder.size = Vector2(sz.x - 2 * c0.x, th)
		if tex.has("hBottomBorder"):
			var bh: float = tex.hBottomBorder.tex.get_height() * scale
			tex.hBottomBorder.position = Vector2(c0.x, sz.y - bh); tex.hBottomBorder.size = Vector2(sz.x - 2 * c0.x, bh)
		if tex.has("hLeftBorder"):
			var lw: float = tex.hLeftBorder.tex.get_width() * scale
			tex.hLeftBorder.position = Vector2(0, c0.y); tex.hLeftBorder.size = Vector2(lw, sz.y - 2 * c0.y)
		if tex.has("hRightBorder"):
			var rw: float = tex.hRightBorder.tex.get_width() * scale
			tex.hRightBorder.position = Vector2(sz.x - rw, c0.y); tex.hRightBorder.size = Vector2(rw, sz.y - 2 * c0.y))
	return box
