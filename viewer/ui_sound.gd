# The interface's own sounds: a control's click, its mouse-over, a window's opening and closing.
# From the game's UI records alone (group 46, the same dialogs ui_dialog.gd draws); nothing here
# names a dialog, a control or a sound.
#
# THE RECORDS (read with swprobe on InventoryGrid 157080 and StyleButtons 3944):
#   UIDialogDefinition {tUIRoot, tTemplates[], ptStyles[]}: controls {szName, ptInlineStyle[0],
#     arChildren[], ptTemplateInstanceConfig[].tStyleOverrides[] {szPathToControl, tStyle[0]}}.
#   A style of a control that can be clicked (UIButtonStyle, UIRadioButtonStyle, UICheckBoxStyle,
#     UIItemButtonStyle, UIListBoxStyle ...) has tClickSounds.hOptionalUIControlClickSoundsFields
#     {snoClickSound, snoMouseOverSound}: the inventory's sort_inventory -> Play_UI_Menu_Inv_Sort
#     (675984) and Play_UI_Menu_Generic_Button_Hover (157384), StatDetailsButton ->
#     Play_UI_Menu_Generic_Button_Click (137607).
#   Any style's hOptionalUIControlFields {snoOnOpenSound, snoOnCloseSound}: played when the control
#     comes to be shown and when it goes (a window, a panel, a flyout).
#   A field the style does not give comes from its parent: hParentStyle {snoUI, szControlName}
#     names a control of that dialog by the hash of its name (ui_dialog.gd name_hash), or one of
#     its named styles ptStyles[] {szStyleName, nKey, ptStyle[0]} by nKey; StyleButtons 3944 holds
#     the buttons' common sounds in 65 such styles.
#
# OURS / HYPOTHESIS:
#   - a value written as null in a style ("snoClickSound": null) is taken as "not given here":
#     the parent's holds (whether the game reads it as "no sound" is not known).
#   - controls are found by name in their dialog; two of one name (the children of two templates)
#     share the first one's sounds.
#   - a control's open sound plays when it turns visible in the tree, its close sound when it
#     turns hidden, not during the first second after it is built (screens build hidden parts).
# NOT DONE: the other sounds of the styles (snoRightClickSound, snoHeldButtonProgressSound, check
# boxes' snoSelectedCheckBoxSound, combo boxes' snoOnExpandSound, scrollbars, radio buttons'
# snoOnSelectedSound, the skill tree's), style overrides of a template instance
# (tStyleOverrides), sounds a screen's code plays itself (an item picked up or dropped:
# ActorItemData.snoItemInventorySound; buying, selling, a failed action).
extends RefCounted

const Rules = preload("res://viewer/rules.gd")

const WwiseMusic = preload("res://viewer/wwise_music.gd")

static var PARENT_DEPTH: int = Rules.whole("sound.ui_parent_depth", 8)  # ours: styles falling back on styles
static var VOICES: int = Rules.whole("sound.ui_voices", 4)  # ours
static var UI_DB: float = Rules.num("sound.ui_db", -6.0)  # ours
static var QUIET_AFTER_BUILD: int = Rules.whole("sound.ui_quiet_after_build", 1000)  # ms, ours (see the header)

static var _dialogs := {}        # dialog -> {name hash -> {"click", "over", "open", "close", "parent": [dialog, hash]}}, or "wait"
static var _streams := {}        # sound -> AudioStream, null, or "wait"
static var _players: Array = []
static var report := true
static var _said := {}


static func _sno(v) -> int:
	if v is Dictionary:
		if v.has("value") and not v.has("sno"):   # a bindable field: {data_store, data_path, value}
			return _sno(v.value)
		return int(v.get("sno", -1))
	if v is float or v is int:
		return int(v)
	return -1


static func name_hash(s: String) -> int:   # as ui_dialog.gd's
	var h := 0
	for b in s.to_lower().to_utf8_buffer():
		h = (h * 33 + b) & 0xFFFFFFFF
	return h


# A dialog's controls with what their own styles say: {name hash -> {click, over, open, close, parent}}.
static func read(p_storage, dialog: int) -> Dictionary:
	var out := {}
	var d = JSON.parse_string(p_storage.record_json(dialog)) if dialog > 0 else null
	if not (d is Dictionary):
		return out
	var roots: Array = [d.get("tUIRoot")]
	for k in ["tTemplates", "ptStyles"]:
		if d.get(k) is Array:
			roots.append_array(d.get(k))
	for r in roots:
		_walk(r, out)
	return out


# The other sounds a style may hold (UIButtonStyle, UICheckBoxStyle, UIComboBoxStyle,
# UIGridSelectStyle, UIRadioButtonStyle, UIScrollbarStyle, UIHotkeyStyle, UIProgressBarStyle:
# their hOptional...Fields): field -> our kind. Found by the field's name anywhere in the style.
const MORE := {"snoRightClickSound": "right", "snoMiddleClickSound": "middle", "snoHeldButtonProgressSound": "hold",
	"snoSelectedCheckBoxSound": "check", "snoDeselectedCheckBoxSound": "uncheck", "snoOnExpandSound": "expand",
	"snoOnCollapseSound": "collapse", "snoOnSelectedSound": "select", "snoScrollbarMouseOverSound": "scroll_over",
	"snoScrollbarClickSound": "scroll_click", "snoOnActionSound": "action", "snoOnHeldActionSound": "held_action",
	"snoProgressChangingSound": "progress"}
static func _more(v, e: Dictionary, depth := 0) -> void:
	if depth > 5:
		return
	if v is Dictionary:
		for k in v:
			if MORE.has(k):
				if _sno(v[k]) > 0 and int(e.get(MORE[k], -1)) <= 0:
					e[MORE[k]] = _sno(v[k])
			elif String(k) != "hParentStyle" and (v[k] is Dictionary or v[k] is Array):
				_more(v[k], e, depth + 1)
	elif v is Array:
		for x in v:
			_more(x, e, depth + 1)


static func _walk(c, out: Dictionary) -> void:
	if not (c is Dictionary):
		return
	var name := String(c.get("szName", ""))
	var key := name_hash(name)
	var st = c.get("ptInlineStyle")
	if c.has("szStyleName"):   # a named style (ptStyles[]: szStyleName, nKey, ptStyle[0]); parents name it by nKey
		name = String(c.szStyleName)
		key = int(c.get("nKey", name_hash(name)))
		st = c.get("ptStyle")
	var style: Dictionary = st[0] if st is Array and not (st as Array).is_empty() and st[0] is Dictionary else {}
	if name != "" and not out.has(key):
		var e := {"name": name, "click": -1, "over": -1, "open": -1, "close": -1, "parent": []}
		var cs = style.get("tClickSounds")
		if cs is Dictionary and cs.get("hOptionalUIControlClickSoundsFields") is Dictionary:
			e.click = _sno(cs.hOptionalUIControlClickSoundsFields.get("snoClickSound"))
			e.over = _sno(cs.hOptionalUIControlClickSoundsFields.get("snoMouseOverSound"))
		for k in style:
			if String(k).begins_with("hOptional") and style[k] is Dictionary:
				if (style[k] as Dictionary).has("snoOnOpenSound"):
					e.open = _sno(style[k].snoOnOpenSound)
				if (style[k] as Dictionary).has("snoOnCloseSound"):
					e.close = _sno(style[k].snoOnCloseSound)
		_more(style, e)
		var ps = style.get("hParentStyle")
		if ps is Dictionary and _sno(ps.get("snoUI")) > 0 and int(ps.get("szControlName", 0)) != 0:
			e.parent = [_sno(ps.snoUI), int(ps.szControlName)]
		out[key] = e
	for ch in c.get("arChildren", []) if c.get("arChildren") is Array else []:
		_walk(ch, out)


# The sound of a control for "click", "over", "open" or "close", following its parent styles;
# -1: none. `dialogs`: dialog -> read() (the caller's cache; dialogs not in it are read here).
static func sound_of(p_storage, dialogs: Dictionary, dialog: int, control_hash: int, kind: String, depth := 0) -> int:
	if dialog <= 0 or depth > PARENT_DEPTH:
		return -1
	if not dialogs.has(dialog):
		if WwiseMusic.storage_busy():
			return -1   # a parent style's dialog is not read while the worker reads the storage
		dialogs[dialog] = read(p_storage, dialog)
	if not (dialogs[dialog] is Dictionary):
		return -1
	var e = (dialogs[dialog] as Dictionary).get(control_hash)
	if not (e is Dictionary):
		return -1
	if int(e.get(kind, -1)) > 0:
		return int(e[kind])
	if (e.parent as Array).size() == 2:
		return sound_of(p_storage, dialogs, int(e.parent[0]), int(e.parent[1]), kind, depth + 1)
	return -1


# ---------------------------------------------------------------- in play (ui_dialog.gd calls wire)

# A control ui_dialog.gd has just made: its sounds are tied to its signals.
static func wire(p_storage, dialog: int, name: String, c: Control) -> void:
	if p_storage == null or dialog <= 0:
		return
	_ask(p_storage, dialog)
	var h := name_hash(name)
	var built := Time.get_ticks_msec()
	if c is BaseButton:
		var b := c as BaseButton
		b.pressed.connect(func():
			if b.toggle_mode and has(p_storage, dialog, h, "check" if b.button_pressed else "uncheck"):
				return   # a box that is ticked sounds by its own sounds below
			play(p_storage, dialog, h, "click"))
		c.mouse_entered.connect(func(): play(p_storage, dialog, h, "over"))
		b.toggled.connect(func(on): play(p_storage, dialog, h, "check" if on else "uncheck"))
		# the right and the middle button; a button held down (ours: after sound.ui_hold_after s)
		c.gui_input.connect(func(ev):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
				play(p_storage, dialog, h, "right")
			elif ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_MIDDLE:
				play(p_storage, dialog, h, "middle"))
		b.button_down.connect(func():
			if not has(p_storage, dialog, h, "hold") or not b.is_inside_tree():
				return
			await b.get_tree().create_timer(Rules.num("sound.ui_hold_after", 0.3)).timeout
			if is_instance_valid(b) and b.button_pressed and not b.toggle_mode:
				play(p_storage, dialog, h, "hold"))
	if c is OptionButton:
		var pop := (c as OptionButton).get_popup()
		pop.about_to_popup.connect(func(): play(p_storage, dialog, h, "expand"))
		pop.popup_hide.connect(func(): play(p_storage, dialog, h, "collapse"))
		(c as OptionButton).item_selected.connect(func(_i): play(p_storage, dialog, h, "select"))
	if c is ItemList:
		(c as ItemList).item_selected.connect(func(_i): play(p_storage, dialog, h, "select"))
	var bar = (c as ScrollContainer).get_v_scroll_bar() if c is ScrollContainer else (c if c is ScrollBar else null)
	if bar != null:
		(bar as Control).mouse_entered.connect(func(): play(p_storage, dialog, h, "scroll_over"))
		(bar as Control).gui_input.connect(func(ev):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				play(p_storage, dialog, h, "scroll_click"))
	c.visibility_changed.connect(func():
		if c.is_inside_tree() and Time.get_ticks_msec() - built > QUIET_AFTER_BUILD:
			play(p_storage, dialog, h, "open" if c.is_visible_in_tree() else "close"))


# Whether a control has a sound of this kind (its dialog read already; false while it is not).
static func has(p_storage, dialog: int, control_hash: int, kind: String) -> bool:
	return _dialogs.get(dialog) is Dictionary and sound_of(p_storage, _dialogs, dialog, control_hash, kind) > 0


static func _game():
	var loop = Engine.get_main_loop()
	return (loop as SceneTree).root.get_node_or_null("Game") if loop is SceneTree else null


# The dialog's sounds read on the worker (Game.run) when there is one, so the first click is not late.
static func _ask(p_storage, dialog: int) -> void:
	if _dialogs.has(dialog):
		return
	var g = _game()
	if g != null and g.has_method("run"):
		if g.run(func(): return read(p_storage, dialog), func(r): _dialogs[dialog] = r):
			_dialogs[dialog] = "wait"
		return   # busy: asked again with the next control, or read at the first sound


static func play(p_storage, dialog: int, control_hash: int, kind: String) -> void:
	if _dialogs.get(dialog) is String:
		return   # still being read
	if not _dialogs.has(dialog):
		_ask(p_storage, dialog)   # the worker was busy when the control was made
		if not _dialogs.has(dialog) or _dialogs[dialog] is String:
			if _game() != null:
				return   # read on the worker; in a check (no Game) it is read here below
	var sound := sound_of(p_storage, _dialogs, dialog, control_hash, kind)
	if sound > 0:
		play_sound(p_storage, sound, "%s of control \"%s\" in dialog %d" % [kind, String(_dialogs[dialog][control_hash].name), dialog])


# One SoundDefinition played as an interface sound (also item_sound.gd's). `what`: for the report.
static func play_sound(p_storage, sound: int, what := "") -> void:
	if sound <= 0 or p_storage == null:
		return
	if not _streams.has(sound) and WwiseMusic.storage_busy():
		_later(p_storage, sound, what, true)   # the worker reads the storage: read when it is free
		return
	if not _streams.has(sound):
		_read_sound(p_storage, sound, what, Time.get_ticks_msec())
		return
	if _streams[sound] is AudioStream:
		_sound(_streams[sound])
	elif _streams[sound] is String:
		_asked[sound] = Time.get_ticks_msec()   # being read: heard when it comes, if soon


# A sound read before it is needed (a window's buttons, when they are made), so that the first
# press is heard at once. Played by play_sound() only.
static func prepare(p_storage, sound: int, what := "") -> void:
	if sound > 0 and p_storage != null and _game() != null and not _streams.has(sound):
		_later(p_storage, sound, what, false)


const LATE := 400          # ms, ours: a sound read later than this after it was asked for is not played
const TRY_EVERY := 0.1     # s, ours: how often the queue looks whether the worker is free
static var _asked := {}    # sound -> when it was last asked to be heard (ticks)
static var _queue := {}    # sound -> [storage, what]: to be read when the worker is free
static var _waiting := false

static func _later(p_storage, sound: int, what: String, heard: bool) -> void:
	if heard:
		_asked[sound] = Time.get_ticks_msec()
	if not _queue.has(sound):
		_queue[sound] = [p_storage, what]
	_next_later()


static func _next_later() -> void:
	var loop = Engine.get_main_loop()
	if _waiting or _queue.is_empty() or not loop is SceneTree:
		return
	_waiting = true
	(loop as SceneTree).create_timer(TRY_EVERY).timeout.connect(func():
		_waiting = false
		if not WwiseMusic.storage_busy():
			# a sound someone pressed for goes before those read ahead, the latest first
			var order := _queue.keys()
			order.sort_custom(func(x, y): return int(_asked.get(x, -1)) > int(_asked.get(y, -1)))
			for sound in order:
				var q: Array = _queue[sound]
				if not is_instance_valid(q[0]) or _streams.has(sound):
					_queue.erase(sound)
					continue
				if _read_sound(q[0], sound, q[1], int(_asked.get(sound, -LATE - 1))):
					_queue.erase(sound)
				break   # one at a time: the worker is taken now
		_next_later())


# Reads a sound's stream (on the worker when there is one) and plays it when it was asked for
# lately. Returns false when the worker took another job.
static func _read_sound(p_storage, sound: int, what: String, asked_at: int) -> bool:
	_asked[sound] = asked_at
	var work := func():
		var whole: Array = load("res://viewer/event_sound.gd").read(p_storage, sound)
		if whole[0] != null:
			return [whole[0], String(p_storage.sno_info(sound).get("name", "?")) if report else ""]
		var ogg := PackedByteArray()
		var se := WwiseMusic.sound_event(p_storage, sound)
		if int(se.bank) > 0 and p_storage.has_method("bank_file_ogg"):   # a bank of files: the event names its own
			var files := WwiseMusic.event_files(WwiseMusic.open(p_storage, int(se.bank)), int(se.event))
			if not files.is_empty():
				ogg = p_storage.bank_file_ogg(int(se.bank), int(files[0]))
		if ogg.is_empty():
			ogg = p_storage.sound_ogg(sound)
		return [AudioStreamOggVorbis.load_from_buffer(ogg) if not ogg.is_empty() else null,
			String(p_storage.sno_info(sound).get("name", "?")) if report else ""]
	var done := func(r: Array):
		var s = r[0]
		_streams[sound] = s
		if report:
			print("ui sound: %s -> sound %d (%s)%s" % [what, sound, r[1], "" if s != null else ": cannot be read"])
		if Time.get_ticks_msec() - int(_asked.get(sound, 0)) <= LATE or _game() == null:
			_sound(s)
	var g = _game()
	if g != null and g.has_method("run"):
		if g.run(work, done):
			_streams[sound] = "wait"
			return true
		return false
	done.call(work.call())
	return true


static func _sound(s) -> void:
	if not (s is AudioStream):
		return
	var loop = Engine.get_main_loop()
	if not (loop is SceneTree):
		return
	_players = _players.filter(func(p): return is_instance_valid(p))
	var p: AudioStreamPlayer = null
	for q: AudioStreamPlayer in _players:
		if not q.playing:
			p = q
			break
	if p == null:
		if _players.size() >= VOICES:
			p = _players.pop_front()
		else:
			p = AudioStreamPlayer.new()
			p.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
			p.volume_db = UI_DB
			(loop as SceneTree).root.add_child(p)
	if not _players.has(p):
		_players.append(p)
	p.stream = s
	p.play()
