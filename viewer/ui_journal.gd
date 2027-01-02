extends Control
# The quest journal: the template Journal_Template of the game's dialog Map (4015), its rows the template Quest_Template, its words the
# string list QuestLog (4147). What stands in it: the quests taken (the hero's book, quest_ledger.gd), the one tracked, those done.
# The tabs are the record's: all, the campaign's, those of priority (fPrioritySideQuest), side quests, the season's.
# OURS: a click on a quest taken tracks it (side_play.gd), one with the right button gives it up, after a second one; the quests done
# stand below the others, and the objective of the phase stands on the row's own line.

const UiDialog = preload("res://viewer/ui_dialog.gd")
const UiGuide = preload("res://viewer/ui_guide.gd")
const GameText = preload("res://viewer/game_text.gd")
const Ledger = preload("res://viewer/quest_ledger.gd")
const Offers = preload("res://viewer/quest_offers.gd")
const DIALOG := 4015
const TEMPLATE := "Journal_Template"
const ROW := "Quest_Template"
const WORDS := 4147
const SEASON := 1          # ePrioritySideQuestType, GlobalUIData.arPrioritySideQuestIcons[1]
const TABS := {"AllQuests_Button": "", "CampaignQuest_Button": "campaign", "PriorityQuest_Button": "priority", "SideQuest_Button": "side", "SeasonQuest_Button": "season"}
const HEADS := {"campaign": "Campaign_Header", "priority": "PriorityQuest_Header", "side": "SideQuest_Header", "season": "SeasonQuest_Header"}

var storage
var ui
var play                 # prologue.gd
var tab := ""
var _dlg: UiDialog
var _root: Control
var _made := []                  # make_window's, until the window is built of it
var _box: Control
var _list: VBoxContainer
var _named := {}         # quest -> its name
var _goals := {}         # [quest, phase] -> what it asks for
var _to_give_up := -1


func setup(p_storage, p_ui, p_play) -> void:
	storage = p_storage
	ui = p_ui
	play = p_play
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func is_open() -> bool:
	return visible


func close() -> void:
	visible = false


func open() -> void:
	if not _build():
		return
	_to_give_up = -1
	visible = true
	_fill()


func word(label: String) -> String:
	return GameText.plain(String(storage.text(WORDS, label)))


## What the journal holds: [{quest, kind, name, goal, state}], state "tracked", "taken" or "done". The campaign's quest in play first,
## the rest as taken; the quests done last, the latest first.
func entries() -> Array:
	var out := []
	var r = play.runner
	var book: Dictionary = r.book if r != null and is_instance_valid(r) else {}
	var kinds := func(q: int) -> String:
		if not Offers.all.has(q):
			return "campaign"
		var prio := int(Offers.all[q].prio)
		return "side" if prio < 0 else ("season" if prio == SEASON else "priority")
	for a in book.get("active", []):
		var q := int(a.quest)
		if not Offers.all.has(q) and q != int(play.quest) and q != int(play.set_aside) and not play.side_play.is_stronghold(q):
			continue      # (a small quest beside the one in play)
		out.append({"quest": q, "kind": kinds.call(q), "state": "tracked" if q == int(play.quest) else "taken", "phase": int(r.current) if q == int(play.quest) else int(a.get("phase", -1))})
	out.sort_custom(func(a, b): return a.state == "tracked" and b.state != "tracked")
	var seen := {}
	for q in (book.get("done", []) as Array) + (play.done_quests as Array):
		seen[int(q)] = true
	var done := seen.keys()
	done.reverse()
	for q in done:
		out.append({"quest": q, "kind": kinds.call(q), "state": "done", "phase": -1})
	for e in out:
		e["name"] = _name_of(int(e.quest))
		e["goal"] = _goal_of(int(e.quest), int(e.phase)) if e.state != "done" else ""
		e["tells"] = _tells_of(int(e.quest), int(e.phase)) if e.state != "done" else ""
	return out.filter(func(e): return e.name != "")      # (a quest without a name is none the game shows)


func _name_of(quest: int) -> String:
	if not _named.has(quest):
		_named[quest] = GameText.plain(String(storage.text(quest, "Name")))
	return _named[quest]


# What its phase asks for: the header of the phase's first callback that has one (quest_runner.gd header()).
func _goal_of(quest: int, phase: int) -> String:
	if play.runner != null and is_instance_valid(play.runner) and quest == int(play.runner.quest_id):
		return GameText.plain(play.runner.header())
	if not _goals.has([quest, phase]):
		var texts: Dictionary = storage.texts(quest)
		var rec = JSON.parse_string(storage.record_json(quest))
		var got := ""
		for p in (rec.get("arQuestPhases", []) if rec is Dictionary else []):
			if int(p.get("dwUID", -1)) == phase:
				for cs in p.get("arCallbackSets", []):
					for cb in cs.get("arCallbacks", []):
						if got == "":
							got = String(texts.get("Callback%dHeader" % int(cb.dwUID), ""))
		_goals[[quest, phase]] = GameText.plain(got)
	return _goals[[quest, phase]]


## The story of a phase: its text "Phase<dwUID>Description"; a phase that has none of its own is told by the one its
## dwAlternateTextPhaseUID names (79 quests).
static func tells(record: Dictionary, texts: Dictionary, phase: int) -> String:
	var said := String(texts.get("Phase%dDescription" % phase, ""))
	for p in record.get("arQuestPhases", []):
		if said == "" and int(p.get("dwUID", -1)) == phase:
			said = String(texts.get("Phase%dDescription" % int(p.get("dwAlternateTextPhaseUID", -1)), ""))
	return said


var _told := {}
func _tells_of(quest: int, phase: int) -> String:
	if not _told.has([quest, phase]):
		var rec = JSON.parse_string(storage.record_json(quest))
		_told[[quest, phase]] = GameText.plain(tells(rec, storage.texts(quest), phase)) if rec is Dictionary else ""
	return _told[[quest, phase]]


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
	# HYPOTHESIS: the texts' nTop of 45 is no gap in their stack: the row is 58 high, its margins of 2 and 10 and two lines of 23
	d.patch = {"Quest_Act_Text": {"nTop": 0.0}, "Quest_Title_Text": {"nTop": 0.0}}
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
	for n in ["Left_ControllerNavigation", "Right_ControllerNavigation", "Journal_Legend_BG", "Journal_Button_Controller_InputText", "Journal_Button_MKB_InputText",
			"CampaignQuest_NotificationBlinker", "PriorityQuest_NotificationBlinker", "SideQuest_NotificationBlinker", "SeasonQuest_NotificationBlinker", "Journal_NotificationBlinker"]:
		var c = _at(n)
		if c is Control:
			c.visible = false
	var b = _at("Journal_Button")
	if b is BaseButton:
		b.pressed.connect(close)
	for n in TABS:
		var t = _at(n)
		if t is BaseButton:
			t.visible = true
			t.pressed.connect(func():
				tab = TABS[n]
				_fill.call_deferred())
	_list = UiGuide._scroller(_at("tree"))
	return _list != null


func _fill() -> void:
	UiGuide._empty(_list)
	var all := entries()
	var shown := all.filter(func(e): return tab == "" or e.kind == tab)
	for n in TABS:
		var t = _at(n)
		if t is BaseButton:
			t.set_pressed_no_signal(TABS[n] == tab)
	var none = _at("Quest_EmptyText")
	if none is Control:
		none.visible = shown.is_empty()
	var k := maxf(0.01, size.y / UiDialog.DESIGN.y)
	_root.scale = Vector2(k, k)
	var area := Vector2(size.x / k, UiDialog.DESIGN.y)
	_root.size = area
	_dlg._place(_box, {}, area)
	var width: float = maxf(200.0, (_list.get_parent().get_parent() as Control).size.x)      # (known once the window is laid out)
	for e in shown:
		_row(e)
	for c in _list.get_children():      # the list is ours: its rows are laid out one by one, each as high as its record or its words
		c.custom_minimum_size = Vector2(width, _dlg._place(c, {}, Vector2(width, 0.0)).y)


func _row(e: Dictionary) -> void:
	var c: Control = _dlg.instance_template(ROW)
	if c == null:
		return
	c.visible = true
	_list.add_child(c)
	c.set_meta("quest", int(e.quest))
	for n in ["questlog_new", "NewIndicator", "Quest_Limited_Text", "Quest_Level_Text", "Status_Limited", "Status_Blocked"]:
		var x = c.find_child(n, true, false)
		if x is Control:
			x.visible = false
	var line := word(HEADS[e.kind])
	if e.state == "done":
		line += ": " + word("Completed")
	elif int(e.quest) == _to_give_up:
		line = word("Abandon")
	elif String(e.goal) != "":
		line += ": " + String(e.goal)
	_show(c.find_child("Quest_Act_Text", true, false), line)
	_show(c.find_child("Quest_Title_Text", true, false), String(e.name))
	c.modulate.a = 0.55 if e.state == "done" else 1.0      # ours
	var b = c.find_child("button", true, false)
	if b is BaseButton:
		b.set_pressed_no_signal(e.state == "tracked")
		b.tooltip_text = word("Tracked_Highlight") if e.state == "tracked" else (word("Quest_Track") if e.state == "taken" else "")
		if String(e.get("tells", "")) != "":      # OURS: shown with the row's tip (the journal's own page of a quest is not built)
			b.tooltip_text = String(e.tells) + "\n\n" + b.tooltip_text
		if e.state == "done":
			return
		b.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
				give_up(int(e.quest)))
		b.pressed.connect(func():
			play.side_play.track(int(e.quest))
			close())


## The first asks, the second gives the quest up. The campaign's stay.
func give_up(quest: int) -> void:
	if not Offers.all.has(quest):
		return
	if _to_give_up != quest:
		_to_give_up = quest
	else:
		_to_give_up = -1
		await play.side_play.abandon(quest)
	if visible:
		_fill()


func _show(l, text: String) -> void:
	if l is Label:
		_dlg.rich_text(l, text)


func _unhandled_input(e: InputEvent) -> void:
	if visible and e.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
