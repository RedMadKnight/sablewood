extends Control
# The regions' progress window: the template RegionProgressRewards_Overlay of the game's dialog Map (4015): the regions' tabs, the
# five rewards (template RegionProgress_rewards, "Odbierz") and the six kinds of deeds with their counts.

signal claimed(gift: Dictionary)

const UiDialog = preload("res://viewer/ui_dialog.gd")
const UiAchievements = preload("res://viewer/ui_achievements.gd")
const Renown = preload("res://viewer/renown.gd")
const DIALOG := 4015
const TEMPLATE := "RegionProgressRewards_Overlay"
const TAB := "Region_"
const TILES := 6

var book: Renown
var storage
var ui
var at := 0
var _dlg: UiDialog
var _root: Control
var _made := []                  # make_window's, until the window is built of it
var _box: Control
var _kinds := {}                 # tile -> its kind
var _icons := {}                 # tile -> the icon its record gives
var _fills := {}
var _record = null


func setup(p_storage, p_ui, p_book) -> void:
	storage = p_storage
	ui = p_ui
	book = p_book
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func is_open() -> bool:
	return visible


func close() -> void:
	visible = false


func open() -> void:
	if book.regions.is_empty() or not _build():
		return
	visible = true
	_fill()


func _at(n: String):
	return _box.find_child(n, true, false)


## The window read and made out of the tree: seconds, so player_progress.gd asks the worker for it. [] when it stands already.
func make_window() -> Array:
	if _root != null:
		return []
	var d := UiDialog.new(storage, ui)
	d.linked = true
	d.templates_by_hash = true
	d.grows = true
	d.dialog = d._dialog_of(DIALOG)       # the whole map is not built for it
	d.dialog_id = DIALOG
	return [d, d.instance_template(TEMPLATE)]


func take_window(made: Array) -> void:
	if _root == null and _made.is_empty():
		_made = made
	else:
		made[1].free()


func _build() -> bool:
	if _box != null:
		return true
	if _made.is_empty():
		_made = make_window()
	_dlg = _made[0]
	_dlg.wire_sounds()
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_box = _made[1]
	if _box == null:
		return false
	_box.visible = true
	_root.add_child(_box)
	for n in ["Locked_Content", "Region_ControllerLeft", "Region_ControllerRight", "Overlay_LegendStack", "Reward_Conditions"]:
		var c = _at(n)
		if c is Control:
			c.visible = false
	for n in ["Overlay_Close", "Overlay_KBM_CloseButton", "Region_Overlay_BG_Button"]:
		var b = _at(n)
		if b is BaseButton:
			b.pressed.connect(close)
	for i in book.regions.size():
		var tab = _at(TAB + String(book.regions[i].key))
		if tab is BaseButton:
			tab.visible = true
			tab.tooltip_text = _dlg._plain(String(book.regions[i].title))
			tab.pressed.connect(func():
				at = i
				_fill.call_deferred())
	for i in range(1, TILES + 1):      # a tile's words tell what it counts
		var l = _at("Overlay_Icons_%d" % i).find_child("RegionProgress_Name_Overlay", true, false) if _at("Overlay_Icons_%d" % i) is Control else null
		for kind in Renown.WORDS:
			if l is Label and _dlg._plain(l.text).to_lower() == _dlg._plain(String(book.words.get(Renown.WORDS[kind], "?"))).to_lower():
				_kinds[i] = kind
	for i in range(1, 6):
		var one = _at("Rewards_%d" % i)
		var b = one.find_child("Claim_Button", true, false) if one is Control else null
		if b is BaseButton:
			b.pressed.connect(func():
				var gift := book.claim(at, i - 1)
				if not gift.is_empty():
					claimed.emit(gift)
					_fill.call_deferred())
	return true


func _fill() -> void:
	var r: Dictionary = book.regions[at]
	var have := book.points(at)
	_show(_at("Overlay_Region_Title"), String(r.title))
	_show(_at("Overlay_Region_Complete"), String(book.words.get("RegionProgress_TotalPoints", "{s1}")).replace("{s1}", str(have)))
	for i in book.regions.size():
		var tab = _at(TAB + String(book.regions[i].key))
		if tab is BaseButton:
			tab.set_pressed_no_signal(i == at)
			var fresh = tab.find_child("Region_tab_NewIcon", true, false)
			if fresh is Control:
				fresh.visible = range(book.regions[i].tiers.size()).any(func(t): return book.can_claim(i, t))
	for i in r.tiers.size():
		var one = _at("Rewards_%d" % (i + 1))
		if one is Control:
			_reward(one, i, have)
	for i in _kinds:
		var tile: Control = _at("Overlay_Icons_%d" % i)
		var kind: String = _kinds[i]
		var n := book.count(at, kind)
		var named := String(r.caches_name) if kind == "caches" and r.caches_name != "" else String(book.words.get(Renown.WORDS[kind], ""))
		_show(tile.find_child("RegionProgress_Name_Overlay", true, false), named)
		_show(tile.find_child("RegionProgress_Renown_Value", true, false), String(book.words.get("RenownValue", "{s1}")).replace("{s1}", str(int(book.worth[kind]))))
		_show(tile.find_child("RegionProgress_Count_Overlay", true, false),
			String(book.words.get("RegionProgress_Complete_Icons_Finished" if n.x >= n.y else "RegionProgress_Complete_Icons", "{s1}/{s2}")).replace("{s1}", str(n.x)).replace("{s2}", str(n.y)))
		if kind == "caches":
			_override_icon(tile.find_child("RegionProgress_Icon_Overlay", true, false), int(r.caches_icon))
	var k := maxf(0.01, size.y / UiDialog.DESIGN.y)
	_root.scale = Vector2(k, k)
	var area := Vector2(size.x / k, UiDialog.DESIGN.y)
	_root.size = area
	_dlg._place(_box, {}, area)
	# the record puts it 1200 under the middle (nBottom), where the game slides it in from: OURS, it stands in the middle at once
	var whole: Control = _at("Region_Overlay")
	whole.position.y = (area.y - whole.size.y) * 0.5
	for i in r.tiers.size():
		var one = _at("Rewards_%d" % (i + 1))
		if one is Control:
			var before := int(r.tiers[i - 1].at) if i > 0 else 0
			_bar(one.find_child("Renown_ProgressBar", true, false), float(have - before) / maxf(1.0, int(r.tiers[i].at) - before))


func _show(l, text: String) -> void:
	if l is Label:
		_dlg.rich_text(l, text)


func _reward(one: Control, tier: int, have: int) -> void:
	var t: Dictionary = book.regions[at].tiers[tier]
	var got := book.is_taken(at, tier)
	var can := book.can_claim(at, tier)
	var before := int(book.regions[at].tiers[tier - 1].at) if tier > 0 else 0
	for n in [["Claim_Button", can], ["AllClaimed_Text", got], ["Locked_Text", not got and not can and have < before], ["Renown_Progress_Content", not got and not can and have >= before],
			["Locked_State", not got and not can and have < before], ["RegionProgress_Status", got or have < before], ["Status_Claimed", got], ["Status_Locked", not got and have < before]]:
		var c = one.find_child(n[0], true, false)
		if c is Control:
			c.visible = n[1]
	_show(one.find_child("Progress_Value", true, false), String(book.words.get("RenownEntryValue", "{s1}/{s2}")).replace("{s1}", str(have)).replace("{s2}", str(int(t.at))))
	# the record has two places for the rewards: what is taken by a click and what comes by itself. HYPOTHESIS: the tracked one, then the gold
	var places := ["Reward_Individual", "Reward_Automatic"]
	for i in places.size():
		var p = one.find_child(places[i], true, false)
		if p is Control:
			p.visible = i < (t.words as Array).size()
			if p.visible:
				_show(p.find_child("1", true, false), String(t.words[i]))
				for n in [["2", false], ["Claimed_Icon", got], ["ZoneReward_BG_Locked", not got and not can], ["ZoneReward_BG_Claimed", got],
						["ZoneReward_BG_NotClaimed", can], ["ZoneReward_Dim", not got and not can]]:
					var c = p.find_child(n[0], true, false)
					if c is Control:
						c.visible = n[1]


func _override_icon(c, handle: int) -> void:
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


# A bar's fill: its hProgressForegroundImage.
func _bar(bar, share: float) -> void:
	if not (bar is Control):
		return
	var old = bar.get_node_or_null("Fill")
	if old != null:
		bar.remove_child(old)
		old.queue_free()
	var clip := Control.new()
	clip.name = "Fill"
	clip.set_meta("ui_piece", true)
	clip.clip_contents = true
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(clip)
	clip.size = Vector2(bar.size.x * clampf(share, 0.0, 1.0), bar.size.y)
	var tr := TextureRect.new()
	tr.texture = _dlg.image(_fill_image("Renown_ProgressBar"))
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.size = bar.size
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip.add_child(tr)


func _fill_image(n: String) -> int:
	if not _fills.has(n):
		if _record == null:
			_record = JSON.parse_string(storage.record_json(DIALOG))
		_fills[n] = UiAchievements._fill_of(_record, n)
	return int(_fills[n])


func _unhandled_input(e: InputEvent) -> void:
	if visible and e.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
