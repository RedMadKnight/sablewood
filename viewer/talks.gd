extends RefCounted

const Rules = preload("res://viewer/rules.gd")
# The talks a person offers of their own (not the quest's), and when.
#
# The records' chain (measured on the prologue's people, 2026-12-23):
#   1. Who has a list. ActorDefinition.ptVOData[].snoConversationList names a conversation list
#      (group 13): Masha 511994 -> 513322, Devmir 511821 -> 513321, Tovri 1070171 -> 1070175.
#      A person placed by a marker may get the list from the marker instead: Vani 450407 and Oswen
#      450103 have no list of their own, their marker sets do (490612 -> 843489, 490617 -> 843464).
#   2. What a list holds. Group 13 has no record in the client's files (the server keeps them), but
#      base/DependencyTable.dat keeps each list's edges: its conversations (group 12) and its
#      conditions (group 51). 821 lists; 746 edges come to them from actors, 260 from marker sets,
#      55 from quests. 843489 -> Frac_Prologue_Vani_OPT_01/03/05/06 and the condition 1270762.
#   3. When it is on offer. The list's conditions are ConditionDefinition trees over the quests'
#      states (QuestSubcondition: snoQuest, eState, nStepUID, bNegate). 1270762
#      "Frac_Prologue_VillagerOptionals" holds while quest 449536 stands at phase 142 or quest 449539
#      runs. SwStorage.condition_holds answers it from the quest progress the play keeps
#      (set_quest_progress, on every phase).
# So a person's talks are: the conversations of their list(s), while the list's conditions allow.
#
# Ours (the client's copy of a marker does not say which of its set's lists is its own, and the
# table's edges do not say which condition goes with which conversation):
#   - a person with no list of their own takes, of the lists of the loaded marker sets, those whose
#     conversations have a line by the person's speaker (a line's snoSpeaker =
#     ActorDefinition.ptVOData[].snoSpeaker);
#   - a list with several conditions is on offer while any of them holds (Oswen's 843464 has two,
#     for different stages of the story; which talks each one opens is on the server).
# The lists a quest gives (edges from group 31) are not used: which person gets them is not in the
# client's files.

const LISTS := 13
const CONVERSATIONS := 12
const CONDITIONS := 51
const MARKER_SETS := 24
const TABLE := "base/DependencyTable.dat"

# How a conversation's lines show, by ConversationDefinition.eConvType (talk_ui.gd draws them,
# quest_runner.gd takes the hero's control only for a panel). Seen on the game's screens:
#   3 (2 510 conversations: the quests' talks with a person) a panel at the bottom, the HUD off;
#   0 (2 742: lines said in passing) and 1 (1 330: a person's own talks, the hero's own lines)
#     a boxed bubble over the speaker and a line in the chat log, the HUD stays.
# Ours: kinds 2, 4, 5 and 6 are shown as bubbles too (not seen on the game's screen yet).
const PANEL_KINDS := [3]

var storage
var ready := false
var lists := {}        # "<list sno>" -> {"convs": [conversation sno], "conds": [condition sno]}
var set_lists := {}    # "<marker set sno>" -> [list sno]
var sets: Array = []   # the marker sets loaded now (quest_runner.gd keeps it)
var _thread: Thread = null
var _path := ""
var _own := {}         # actor sno -> [list sno] by the actor's own record
var _speakers := {}    # actor sno -> [speaker sno]
var _by_set := {}      # actor sno -> [list sno] by the loaded marker sets (emptied when these are others)
var _conv_speakers := {}   # conversation sno -> {speaker sno: true}


func _init(p_storage) -> void:
	storage = p_storage


# The table is read once (a second on a thread) and what it says of the lists is kept on disk, by
# the table's size.
# `run` (Game.run): the whole is read on the game's worker; the table alone is some 50 MB, and read on the main
# thread it held the play's first frame. Without it, at once. False: the worker is busy, ask again.
func start(run := Callable()) -> bool:
	if run.is_valid():
		return run.call(_read, func(_r): pass)
	_read()
	return true


func _read() -> void:
	var bytes: PackedByteArray = storage.read(TABLE)
	_path = "user://talk_lists_%d.json" % bytes.size()
	if FileAccess.file_exists(_path):
		var d = JSON.parse_string(FileAccess.get_file_as_string(_path))
		if d is Dictionary and d.get("lists") is Dictionary and d.get("sets") is Dictionary:
			print("talks: %d lists, %d marker sets with lists, from %s" % [d.lists.size(), d.sets.size(), _path])
			if OS.get_thread_caller_id() == OS.get_main_thread_id():
				_done(d.lists, d.sets)
			else:
				_done.call_deferred(d.lists, d.sets)
			return
	if bytes.size() < 8:
		print("talks: no dependency table (%s); nobody has talks of their own" % TABLE)
		return
	_thread = Thread.new()
	_thread.start(_build.bind(bytes))


# base/DependencyTable.dat: u32 N; N x {i32 group, i32 sno, u32 count, u32 first}; u32 M;
# M x {i32 group, i32 sno}: entry k depends on the M-table's rows first .. first + count - 1.
func _build(b: PackedByteArray) -> void:
	var t0 := Time.get_ticks_msec()
	var out_lists := {}
	var out_sets := {}
	var n := int(b.decode_u32(0))
	var refs := 4 + n * 16 + 4
	if refs > b.size():
		n = 0
	for k in n:
		var o := 4 + k * 16
		var group := b.decode_s32(o)
		if group != LISTS and group != MARKER_SETS:
			continue
		var count := int(b.decode_u32(o + 8))
		var first := int(b.decode_u32(o + 12))
		if refs + (first + count) * 8 > b.size():
			continue
		if group == LISTS:
			var e := {"convs": [], "conds": []}
			for i in count:
				var g := b.decode_s32(refs + (first + i) * 8)
				var s := b.decode_s32(refs + (first + i) * 8 + 4)
				if g == CONVERSATIONS:
					e.convs.append(s)
				elif g == CONDITIONS:
					e.conds.append(s)
			if not e.convs.is_empty():
				out_lists[str(b.decode_s32(o + 4))] = e
		else:
			var own := []
			for i in count:
				if b.decode_s32(refs + (first + i) * 8) == LISTS:
					own.append(b.decode_s32(refs + (first + i) * 8 + 4))
			if not own.is_empty():
				out_sets[str(b.decode_s32(o + 4))] = own
	var f := FileAccess.open(_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"lists": out_lists, "sets": out_sets}))
		f.close()
	print("talks: %d lists and %d marker sets with lists read from %d entries in %d ms" % [out_lists.size(), out_sets.size(), n, Time.get_ticks_msec() - t0])
	call_deferred("_done", out_lists, out_sets)


func _done(p_lists: Dictionary, p_sets: Dictionary) -> void:
	lists = p_lists
	set_lists = p_sets
	ready = true
	_own.clear()
	_by_set.clear()
	_offers.clear()
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null


# The marker sets loaded now (their numbers); a person with no list of their own looks in these.
func set_loaded(p_sets: Array) -> void:
	sets = p_sets.duplicate()
	sets.sort()
	_by_set.clear()
	_offers.clear()


static func _sno(v) -> int:
	if v is Dictionary:
		return int(v.get("sno", -1))
	if v is float or v is int:
		return int(v)
	return -1


func _read_actor(actor: int) -> void:
	var own := []
	var speakers := []
	var r = JSON.parse_string(storage.record_json(actor))
	if r is Dictionary and r.get("ptVOData") is Array:
		for v in r.ptVOData:
			if not (v is Dictionary):
				continue
			var l := _sno(v.get("snoConversationList"))
			if l > 0 and lists.has(str(l)) and not (l in own):
				own.append(l)
			var s := _sno(v.get("snoSpeaker"))
			if s > 0 and not (s in speakers):
				speakers.append(s)
	_own[actor] = own
	_speakers[actor] = speakers


func _speakers_of(conv: int) -> Dictionary:
	if not _conv_speakers.has(conv):
		var into := {}
		var c = JSON.parse_string(storage.record_json(conv))
		if c is Dictionary:
			_walk(c.get("arRootNodes", []), into)
		_conv_speakers[conv] = into
	return _conv_speakers[conv]


func _walk(nodes, into: Dictionary) -> void:
	if not (nodes is Array):
		return
	for n in nodes:
		if not (n is Dictionary):
			continue
		var s := _sno(n.get("snoSpeaker"))
		if s > 0:
			into[s] = true
		_walk(n.get("arChildNodes"), into)


## Whether the actor's speaker has a line in the conversation. While the worker reads what is not known yet: null.
func has_part(conv: int, actor: int):
	if not _speakers.has(actor) or not _conv_speakers.has(conv):
		if storage_busy():
			return null
		if not _speakers.has(actor):
			_read_actor(actor)
	var said := _speakers_of(conv)
	return (_speakers[actor] as Array).any(func(s): return said.has(int(s)))


# The lists of an actor: its own, else those of the loaded marker sets its speaker has lines in.
func lists_of(actor: int) -> Array:
	if not ready or actor <= 0:
		return []
	if not _own.has(actor):
		if storage_busy():
			return []   # asked again next frame: no read beside the worker's
		_read_actor(actor)
	if not (_own[actor] as Array).is_empty() or (_speakers[actor] as Array).is_empty():
		return _own[actor]
	if not _by_set.has(actor):
		if storage_busy():
			return []
		var found := []
		for ms in sets:
			for l in set_lists.get(str(int(ms)), []):
				if int(l) in found or not lists.has(str(int(l))):
					continue
				for c in lists[str(int(l))].convs:
					var sp := _speakers_of(int(c))
					var mine := false
					for s in _speakers[actor]:
						if sp.has(int(s)):
							mine = true
					if mine:
						found.append(int(l))
						break
		_by_set[actor] = found
	return _by_set[actor]


# Whether a list is on offer now: it has no conditions, or one of them holds.
# The answer is kept (the mark over every person asks each frame): it is asked of the storage
# again after refresh() (quest_runner.gd calls it when the quest's phase changes; the conditions
# read the quest progress) and, ours, every rule talks.offer_refresh_seconds as a safeguard for a
# change of progress nobody told of. No read stands beside the worker's (the storage is not for two
# threads): while the worker reads, the answer kept stays, and a list not asked yet is closed.
var _open := {}          # list -> bool
var _open_stale := false
var _open_at := 0.0
func refresh() -> void:
	_open_stale = true


static func storage_busy() -> bool:
	var loop = Engine.get_main_loop()
	var g = (loop as SceneTree).root.get_node_or_null("Game") if loop is SceneTree else null
	return g != null and bool(g.get("busy"))


func _look_again() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if (_open_stale or now - _open_at > Rules.num("talks.offer_refresh_seconds", 2.0)) and not storage_busy():
		_open.clear()
		_offers.clear()
		_open_stale = false
		_open_at = now


func list_open(l: int) -> bool:
	var e: Dictionary = lists.get(str(l), {})
	var conds: Array = e.get("conds", [])
	if conds.is_empty():
		return not e.is_empty()
	_look_again()
	if _open.has(l):
		return _open[l]
	if storage_busy():
		return false
	var holds := false
	for c in conds:
		if storage.condition_holds(int(c)):
			holds = true
			break
	_open[l] = holds
	return holds


# The conversations the actor offers now (the mark over a person and the click on one ask this).
# Kept as long as the lists' own answers are (_open), but not one given while the worker read and something was not known.
# (Asked for the marks, the minimap and the choice of who may speak, each person's lists were gone through several times a
# frame, and each time all the loaded marker sets were written out as the text of a key: in a town 60 to 80 ms of a frame
# went on the marks and as much on the minimap.)
var _offers := {}        # actor -> [conversation sno]
func of_actor(actor: int) -> Array:
	_look_again()
	if _offers.has(actor):
		return _offers[actor]
	var out := []
	var sure: bool = ready and actor > 0
	var those := lists_of(actor)
	if sure and (not _own.has(actor) or (_own[actor] as Array).is_empty() and not (_speakers[actor] as Array).is_empty() and not _by_set.has(actor)):
		sure = false
	for l in those:
		if not list_open(int(l)):
			if not _open.has(int(l)) and not ((lists.get(str(int(l)), {}) as Dictionary).get("conds", []) as Array).is_empty():
				sure = false
			continue
		for c in lists[str(int(l))].convs:
			if not (int(c) in out):
				out.append(int(c))
	if sure:
		_offers[actor] = out
	return out


# The text of a conversation's entry in a person's list of talks: MenuLabel of the conversation's
# string list (Frac_Prologue_Vani_OPT_01: „W końcu jakieś schronienie przed śnieżycą”); "" when it
# has none.
func menu_label(conv: int) -> String:
	return String(storage.text(conv, "MenuLabel"))
