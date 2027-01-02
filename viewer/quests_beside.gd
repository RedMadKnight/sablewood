extends "res://viewer/side_quests.gd"
# The side quests the hero has taken and does not track go on beside the one in play (a child of side_play.gd; docs/11_quests.md QD8).
# One runner each, of the small quests' kind (side_quests.gd Side), from where the hero's book has it:
#   - it hears what the quest in play hears: the fallen, talks, groups, areas and worlds come to, things made and earned, the server's
#     messages; it sees for itself the markers reached, the things used, what is in the bag. Two that count the same foe both count him;
#   - each step is written into the book at once (phase, counts), so a save has all of them;
#   - done, it is completed as the one in play would be: reward, reputation, its things out of the bag, the quests after it offered.
# No limit on how many: the records name none (QuestDefinition and the globals have no such field; GlobalQuestData.unk_68fb226, 40, is
# not understood).
# OURS: it stages nothing. A phase that needs foes called, a cutscene, a countdown, someone to walk with or a message of the server's
# waits until the quest is tracked; then it is the one in play and has all of that. The campaign's quest set aside waits as a whole:
# nearly all its steps are such. Nor does a stronghold's go on outside its land.

const Conditions = preload("res://viewer/quest_conditions.gd")
const HEARD := [24, 28, 41, 87, 97]      # beside PASSED
const LOOK_EVERY := 1.0                  # OURS: s between two looks at which quests are to go on

signal moved(quest: int, uid: int)       # a phase begun or a count that somebody asks for
signal completed_beside(quest: int)

var play = null              # prologue.gd
var kept_by = null           # side_play.gd
var _wait := 0.0
var _own_marks := -1         # how many markers stood when the quests' own were looked for
var _told_of := {}           # quest -> true: why it does not go on was said


## Runs beside `runner` from now on, in place of the one before.
func attach(runner) -> void:
	for id in sides.keys():
		_drop(id)
	_reading.clear()
	_told_of.clear()
	_own_marks = -1
	main = runner
	if not main.posted.is_connected(_on_posted):
		main.posted.connect(_on_posted)
	if main.hero != null and main.hero.has_signal("interacted") and not main.hero.interacted.is_connected(_on_used):
		main.hero.interacted.connect(_on_used)
	_wait = 0.0


func _new_side():
	return Beside.new()


## The quests that are to go on beside the one in play.
func wants() -> Array:
	if not Rules.flag("quests.side_together", true):
		return []
	var small: Array = wanted(main) if main.current >= 0 else []
	return kept_by.active().filter(func(q): return q != int(main.quest_id) and q != int(play.quest) and not kept_by.is_stronghold(q) and not (q in small))


func _ready_to_go() -> bool:
	return main != null and is_instance_valid(main) and not main.is_queued_for_deletion() and main._set_up and int(main.current) >= 0


## Which are to go on is another: those no longer taken stop, the new ones begin.
func look() -> void:
	if not _ready_to_go():
		return
	var want := wants()
	for id in sides.keys():
		if not (id in want):
			_drop(id)
	for id in want:
		if not sides.has(id) and not _reading.has(id):
			_start(id)
	_look_for_own()


func _start(id: int) -> void:
	_reading[id] = true
	var st = main.storage
	var of = main
	var got = await main._on_worker(func():
		var record = JSON.parse_string(st.record_json(id))
		Conditions.read(st, record)
		return [record, st.texts(id)])
	if main != of:      # (another is in play meanwhile: it asks anew)
		return
	_reading.erase(id)
	if not _ready_to_go() or sides.has(id) or not (id in wants()):
		return
	if got == null or not (got[0] is Dictionary):
		if not _told_of.has(id):
			print("quests beside: %d is not read" % id)
		_told_of[id] = true
		return
	begin(id, got[0], got[1])


# A quest's own marker came into the world with a land's layers: what is linked to it is read.
func _look_for_own() -> void:
	if main.markers.size() == _own_marks:
		return
	_own_marks = main.markers.size()
	var lost := sides.values().filter(func(s): return s.links != null and s.links.at == null)
	if lost.is_empty():
		return
	var there := {}
	for k in main.markers:
		there[int(main.markers[k].get("sno", -1))] = true
	for s in lost:
		if there.has(s.quest_id):
			s._read_links()


func _process(dt: float) -> void:
	super(dt)
	_wait -= dt
	if _wait <= 0.0:
		_wait = LOOK_EVERY
		look()


func _on_posted(type: int, params: Dictionary) -> void:
	if not (type in PASSED or type in HEARD) or type == EVENT_ITEM:
		return
	if type == 50 and not (int(params.get("level_area", -1)) in main.areas_now):
		return
	_tell_all(type, params)


const EVENT_ITEM := 18       # (each looks into the bag for itself)


func _tell_all(type: int, params: Dictionary) -> void:
	for s in sides.values():
		if is_instance_valid(s) and s.current >= 0:
			var was: int = s.current
			s._post(type, params)
			if (type in FELL or type == s.SLAIN) and is_instance_valid(s) and s.current >= 0 and s.current != was:
				_hand_to(s)


## The talks the quests beside wait for with this one (quest_runner.gd _talks_of, by side_play.gd).
func talks_with(r, a: Dictionary) -> Array:
	var out := []
	for s in sides.values():
		if is_instance_valid(s) and s.current >= 0:
			for cb in s._callbacks():
				if s._type(cb) == 11 and not s._had(cb) and r.stands_at(a, s._marker_of(cb)) and s.allowed(cb):
					for pf in s._filters(cb.tScriptMessageMap):
						if pf.has("snoConversation"):
							out.append({"conv": s._sno(pf.snoConversation), "marker": s._marker_of(cb), "quest": true})
	return out


## The sets its phase names in the lands `lands` the hero is in: those who wait there stand in them.
func sets_for(lands: Array) -> Array:
	var out := []
	for s in sides.values():
		if is_instance_valid(s) and s.current >= 0:
			for cb in s._callbacks():
				for pf in s._filters(cb.get("tScriptMessageMap", {})):
					var h = pf.get("tMarkerHandle")
					var ms = h.get("snoMarkerSet") if h is Dictionary else null
					if ms is Dictionary and ms.get("sno") != null and not (int(ms.sno) in out) \
							and lands.any(func(z): return String(ms.get("name", "")).begins_with(String(z) + " (")):
						out.append(int(ms.sno))
	return out


func _hero_numbers() -> Array:      # [level, the experience it needs]
	var hero = main.hero
	var level := int(hero.get("level")) if hero != null and "level" in hero else 1
	var fight = hero.get("combat") if hero != null else null
	return [level, int(fight.stats.xp_to_next(level)) if fight != null and fight.get("stats") != null else 0]


# It passed its end phase.
func _done(s) -> void:
	var id: int = s.quest_id
	_drop(id)
	var n := _hero_numbers()
	var qc: Dictionary = Ledger.complete(main.book, s.quest, id, n[0], n[1])
	main._reputation_for("snoQuest", id)
	print("quests beside: %d is complete" % id)
	for rw in qc.rewards:
		print("quests beside: reward of %d: %d experience, %d gold, items %s" % [id, int(rw.experience), int(rw.gold), str(rw.items)])
		main._give(rw, n[0])
	finished.emit(id)
	completed_beside.emit(id)
	_tell.call_deferred(id)


# Event 41 to those that wait for the quest, the one in play too.
func _tell(id: int, _fought := false) -> void:
	if not _ready_to_go():
		return
	if id in wanted(main):
		main._post(QUEST_DONE, {"quest": id})      # (and by it those beside)
	else:
		_tell_all(QUEST_DONE, {"quest": id})


# ---- one of them ----

class Beside extends Side:
	const ALSO := ["Achievement", "Crafter", "Recipe", "ItemType", "Subzone"]      # the runner's own _matches judges them
	const ITEMS_EVERY := 1.0       # OURS
	var _bag := 0.0

	func begin() -> void:
		inventory = main.inventory
		items = main.items
		super()

	func _judges(kind: String) -> bool:
		return kind in JUDGED or kind in ALSO

	func _stands() -> void:
		pass

	func _escort_asked() -> void:
		pass

	func _want_monsters(_uid: int) -> void:
		pass

	func _ended() -> bool:
		return _all_had()

	func _enter(uid: int) -> void:
		if not phases.has(uid):
			current = -1
			spots = []
			owner_node._done(self)
			return
		current = uid
		counts.clear()
		_cooled.clear()
		_sets_done.clear()
		_allowed_now.clear()
		_keep()
		_spots()
		var h := header()
		print("quests beside: %d phase %d \"%s\"" % [quest_id, uid, h])
		owner_node.phase_changed.emit(quest_id, uid, h)
		owner_node.moved.emit(quest_id, uid)
		_post(74, {})
		if current == uid and int(main.world) > 0:
			_post(49, {"world": int(main.world)})
		for a in main.areas_now.duplicate():
			if current == uid:
				_post(50, {"level_area": int(a)})
		if current == uid:
			_fell_before(uid, main._foes_gone)
		if current == uid:
			for id in owner_node.wanted(self):
				if Ledger.is_completed(main.book, id):
					owner_node._tell.call_deferred(id)

	# The book keeps the talks it had while it was the one in play.
	func _keep() -> void:
		var tracked := Ledger.tracked_of(book)
		var st: Dictionary = Ledger.state_of(book, quest_id)
		if st.is_empty():
			st = Ledger.assign(book, quest_id, current)
		var needed := {}
		for cb in _callbacks():
			needed[int(cb.dwUID)] = int(cb.get("nNeeded", 1))
		Ledger.set_phase(book, quest_id, current, counts, (st.talks as Array).duplicate(), needed)
		book.tracked = tracked

	func _post(type: int, params: Dictionary) -> void:
		var uid := current
		var before := counts.duplicate()
		if type == 72:
			# (an area left that the callback does not name is that of its own fight: nobody fights it here)
			params = params.merged({"foe_elsewhere": true}, true)
		super(type, params)
		if current == uid and current >= 0:
			for k in counts:
				if int(counts[k]) != int(before.get(k, 0)) and storage.callback_watched(quest_id, int(k)):
					owner_node.moved.emit(quest_id, current)
					return

	## The hero used an actor: as quest_runner.gd _on_interacted for the quest in play.
	func used(a: Dictionary) -> void:
		if _wanted_world(current) > 0:      # (the use leads into another world: the one in play sends him there)
			return
		for cb in _callbacks():
			var mk := _marker_of(cb)
			if _had(cb) or mk == "" or not (_type(cb) in USES or gives_item(phases[current], cb)) or not main.stands_at(a, mk) or not allowed(cb):
				continue
			print("quests beside: %d: the player used %s" % [quest_id, String(markers[mk].get("name", mk))])
			_hand_items()
			_post(_type(cb), {"actor": int(a.get("actor", -1)), "marker": mk, "groups": _place_groups(cb)})
			return
		super(a)

	func _process(dt: float) -> void:
		if current < 0 or hero == null or not is_instance_valid(hero) or main == null or not is_instance_valid(main) or main.talking or links == null:
			return
		_gone += dt
		if _gone < EVERY:
			return
		dt = _gone
		_gone = 0.0
		_from = _at if _at_phase == current else Vector3.INF
		_at = hero.position
		_at_phase = current
		_step = TriggerShape.step_most(dt)
		for step in [_reached, _inside]:
			var uid := current
			step.call()
			if current != uid or current < 0:
				return
		_bag -= dt
		if _bag <= 0.0:
			_bag = ITEMS_EVERY
			if inventory != null:
				_items_had()
