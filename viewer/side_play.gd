extends Node
# The quests beside the campaign in play: who offers one here and now, its taking, and which of the quests taken is the one tracked
# (a child of prologue.gd; the records: quest_offers.gd; docs/11_quests.md QD8).
#
#   - Each of the side quests is asked whether it can be taken (quest_offers.gd barred) whenever something it may ask for is another.
#   - The sets their givers stand in are put down where the hero is: half of them no subzone lists.
#   - A giver's talk is one of his talks (quest_runner.gd _talks_of); had to its end, the quest is taken. A thing used, an item had,
#     a quest done, a land entered take it likewise.
#   - The one tracked is played in full by the quest runner; the other side quests taken go on beside it, each with its own progress
#     (quests_beside.gd), and the whispers of the land he is in (whispers.gd). The campaign's quest set aside waits (OURS). A quest
#     just taken is tracked (rule quests.side_tracks_new), and when it is over the campaign's goes on.
#   - OURS: another is tracked only in the open world, with no talk, cutscene or change of world under way: asked for before, it waits.
#   - A stronghold's quest goes on while the hero is in its land (rule quests.strongholds_won off).

const Offers = preload("res://viewer/quest_offers.gd")
const Ledger = preload("res://viewer/quest_ledger.gd")
const GameKind = preload("res://viewer/game_kind.gd")
const Conditions = preload("res://viewer/quest_conditions.gd")
const PlayFacts = preload("res://viewer/play_facts.gd")
const Rules = preload("res://viewer/rules.gd")
const Pool = preload("res://viewer/pool.gd")
const Beside = preload("res://viewer/quests_beside.gd")
const Whispers = preload("res://viewer/whispers.gd")
const LocalEvents = preload("res://viewer/local_events.gd")
const WorldEvents = preload("res://viewer/world_events.gd")
const PHASE_BEGUN := 74
const KEPT := "2"            # of the list on the disk

signal taken(quest: int)
signal changed               # what is taken, tracked or open is another

var play                     # prologue.gd
var open := {}               # quest -> its entry (quest_offers.gd all), those that can be taken now
var had := {}                # "quest:way:ask" -> how often
var _wanted := -1            # the quest to be tracked as soon as it can be
var _reading := false
var _task = null
var _key := []
var _look := 0.0
var _runner = null
var _progress_of = null       # player_progress.gd
var _hero = null
var _land := -1              # the land whose stronghold was looked at
var _laid := {}              # view -> sets asked for
var beside = null            # quests_beside.gd: the side quests taken that are not the one tracked
var whispers = null          # whispers.gd: the tasks of the Tree of Whispers
var events = null            # local_events.gd: what happens by the way in the open world
var great = null             # world_events.gd: world bosses, legions, the Helltide


func _ready() -> void:
	beside = Beside.new()
	whispers = Whispers.new()
	events = LocalEvents.new()
	for b in [beside, whispers, events]:
		b.play = play
		b.kept_by = self
		b.moved.connect(_beside_moved)
	beside.completed_beside.connect(func(id: int):
		_items_go(id)
		_key = []
		changed.emit())
	add_child(beside)
	add_child(whispers)
	add_child(events)
	great = WorldEvents.new()
	great.play = play
	great.kept_by = self
	add_child(great)
	if not Rules.flag("quests.side_quests", true) or not Offers.all.is_empty():
		return
	var st = Game.storage.beside() if Game.storage.has_method("beside") else null
	if st == null:
		Game.run_soon(self, func(): return Game.kept_as("quest_offers", KEPT, func(): return Offers.read(Game.storage)), _read_done)
		return
	var got := [{}]
	_task = Pool.add(func(): got[0] = Game.kept_as("quest_offers", KEPT, func(): return Offers.read(st)), "the quests to be taken")
	while not Pool.ended(_task):
		await get_tree().process_frame
	Pool.take(_task)
	_read_done(got[0])


func _read_done(all: Dictionary) -> void:
	Offers.all = all
	print("side play: %d side quests read" % all.size())


func _process(dt: float) -> void:
	var r = play.runner
	if r == null or not is_instance_valid(r) or Offers.all.is_empty() or play.view == null or not is_instance_valid(play.view) or play.view.hero == null:
		return
	if r != _runner:
		_runner = r
		r.posted.connect(_on_posted)
		beside.attach(r)
		whispers.attach(r)
		events.attach(r)
		r.completed.connect(func(_done_now): _items_go(int(r.quest_id)))
		_key = []
	if play.view.hero != _hero:
		_hero = play.view.hero
		_hero.interacted.connect(_on_used)
	if play.get("progress") != null and is_instance_valid(play.progress) and play.progress != _progress_of:
		_progress_of = play.progress
		_progress_of.achievements.earned.connect(func(id): _tell(Offers.EARNED, {"achievement": int(id)}))
		_progress_of.events.happened.connect(_on_happened)
	_look -= dt
	if _look <= 0.0:
		_look = Rules.num("quests.offers_every", 1.0)
		_ask()
		_stronghold()
	_switch()
	if not r.talking and "talk_spots" in _hero:
		for m in places():
			if not (m.at in _hero.talk_spots):
				_hero.talk_spots.append(m.at)


# A quest beside the one in play went on, or something it counted is asked for by a condition: who and what stands is decided again.
var _moves := false
func _beside_moved(_quest: int, _uid: int) -> void:
	if _moves:
		return
	_moves = true
	(func():
		_moves = false
		if play == null or not is_instance_valid(play) or play.runner == null or not is_instance_valid(play.runner) or int(play.runner.current) < 0:
			return
		if play.has_method("_on_counted"):
			play._on_counted(int(play.runner.current))
		if play.has_method("_autosave"):
			play._autosave("a quest beside")).call_deferred()


func book() -> Dictionary:
	return play.runner.book if play.runner != null and is_instance_valid(play.runner) else {}


## Which of GlobalUIData.arPrioritySideQuestIcons marks the quest in play: the campaign's (4), a side quest's own, -1 for none.
func kind_in_play() -> int:
	return int(Offers.all[int(play.quest)].prio) if Offers.all.has(int(play.quest)) else 4


func is_ours(quest: int) -> bool:
	return Offers.all.has(quest) or is_stronghold(quest)


func is_stronghold(quest: int) -> bool:
	return not GameKind.strongholds_of([quest]).is_empty()


func _done() -> Dictionary:
	var out := {}
	for q in (play.done_quests as Array) + (book().get("done", []) as Array):
		out[int(q)] = true
	return out


## The quests taken and not done that are played by this (not the small ones beside them, which the book holds too).
func active() -> Array:
	return (book().get("active", []) as Array).map(func(a): return int(a.quest)).filter(func(q): return is_ours(q))


## For the conditions (prologue.gd _progress): the side quests taken [2, phase, counts] and done [3, -1].
func progress() -> Dictionary:
	var out := {}
	for a in book().get("active", []):
		if is_ours(int(a.quest)):
			out[int(a.quest)] = [2, int(a.get("phase", -1)), Ledger.counts_of(a)]
	for q in book().get("done", []):
		if is_ours(int(q)):
			out[int(q)] = [3, -1]
	return out


func _facts() -> Dictionary:
	var f := PlayFacts.of(play)
	f["progress"] = play._progress(int(play.runner.current))
	f["unset"] = true
	return f


# Which can be taken is asked again when what it goes by is another; the rest (an item, the level) at every look.
func _ask() -> void:
	var r = play.runner
	if r.current < 0 or not r._set_up or Game.busy and open.is_empty():
		return
	var done := _done()
	var having := {}
	for a in book().get("active", []):
		having[int(a.quest)] = true
	var key := [done.size(), having.size(), r.quest_id, r.current, int(_hero.level) if "level" in _hero else 1, play._land, r.areas_now.hash(), Time.get_ticks_msec() / 15000]
	if key == _key:
		_by_state(done)
		return
	_key = key
	var facts := _facts()
	var season := Rules.text("vendors.season", "Eternal")
	var now := {}
	for id in Offers.all:
		if Offers.barred(id, done, having, facts, season) == "":
			now[id] = Offers.all[id]
	if now.keys() != open.keys():
		print("side play: %d side quests can be taken" % now.size())
		open = now
		changed.emit()
	_lay()
	for id in open.keys():
		if not open[id].offered:
			take(id, int(open[id].begin), "its conditions")      # (one a look: the next has other facts)
			return
	_by_state(done)


# The ways that are a state, not a deed: a quest done, an item had, a land the hero is in.
func _by_state(done: Dictionary) -> void:
	var things = null
	for id in open:
		for w in open[id].ways:
			var all_had := true
			var any := false
			for a in w.asks:
				var yes := false
				if int(a.type) == Offers.DONE:
					yes = done.has(int(a.quest))
				elif int(a.type) in Offers.HAD and int(a.item) > 0 and play.inventory != null:
					if things == null:
						things = PlayFacts.items_of(play.inventory)
					yes = things.has(int(a.item))
				elif int(a.type) == Offers.LAND:
					yes = int(a.land) > 0 and int(a.land) == int(play._land)
				elif int(a.type) == Offers.EARNED:
					yes = _earned(int(a.achievement))
				elif int(a.type) == Offers.WORLD:
					# (the hero is in it already; one without a name goes by its condition alone)
					yes = (int(a.entered) <= 0 or int(a.entered) == int(play.runner.world)) and int(play.runner.world) > 0 \
							and ((a.get("roots", []) as Array).is_empty() or Conditions.judge(a.roots, _facts()) == true)
				any = any or yes
				all_had = all_had and (yes or _was_had(id, w, a))
			if any and all_had:
				take(id, int(w.to), "what the hero has done")
				return


func _had_key(id: int, w: Dictionary, a: Dictionary) -> String:
	return "%d:%d:%d" % [id, (open.get(id, Offers.all[id]).ways as Array).find(w), (w.asks as Array).find(a)]


func _was_had(id: int, w: Dictionary, a: Dictionary) -> bool:
	return int(had.get(_had_key(id, w, a), 0)) >= int(a.need)


## Something happened: {type, marker, talk, actor, item, quest}. The quest whose way it ends is taken.
func happened(what: Dictionary) -> void:
	for id in open.keys():
		for w in open[id].ways:
			var any := false
			for a in w.asks:
				if Offers.answers(a, what) and _counts(a):
					had[_had_key(id, w, a)] = int(had.get(_had_key(id, w, a), 0)) + 1
					any = true
			if any and (w.asks as Array).all(func(a): return _was_had(id, w, a)):
				take(id, int(w.to), "event %d" % int(what.type))
				return


func _counts(a: Dictionary) -> bool:
	return (a.get("roots", []) as Array).is_empty() or Conditions.judge(a.roots, _facts()) != false


# An event of the hero's own that quests wait for: the quest in play hears it, the small ones beside it, and (by `posted`) the offers.
func _tell(type: int, params: Dictionary) -> void:
	var r = play.runner
	if r == null or not is_instance_valid(r) or not r._set_up:
		return
	r._post(type, params)
	if r.current < 0:
		happened(params.merged({"type": type}))


func _earned(id: int) -> bool:
	return id > 0 and play.get("progress") != null and is_instance_valid(play.progress) and play.progress.achievements.when.has(id)


# Events 24 and 97 (QST_Craft_Jeweler_01: "a gem made at the jeweller's"). HYPOTHESIS, from the two parameters each has: 24 names the
# craftsman or the recipe, 97 the craftsman and the kind of thing made. Imprinting is the occultist's craft too.
const CRAFTED := 24
const CRAFTED_KIND := 97
func _on_happened(what: String, facts: Dictionary) -> void:
	if what != "crafted" and what != "did_imprint":
		return
	var service = play.shop.get("_service") if play.shop != null and is_instance_valid(play.shop) else null
	var made = facts.get("instance", {})
	var sno := int(made.get("sno", -1)) if made is Dictionary else -1
	var p := {"crafter": int(service.get("crafter", -1)) if service is Dictionary else -1, "recipe": int(facts.get("recipe", -1)),
		"item_type": int(play.items.brief(sno).get("type", -1)) if sno > 0 and play.get("items") != null else -1}
	_tell(CRAFTED, p)
	_tell(CRAFTED_KIND, p)


# OURS (rule quests.items_go): what a quest lists as its own things leaves the bag when it is done or given up.
func _items_go(id: int) -> void:
	if not Offers.all.has(id) or play.inventory == null or play.runner == null or not Rules.flag("quests.items_go", true):
		return
	for x in Offers.items_gone(id, _done()):
		play.runner._take_item(int(x))


func _on_posted(type: int, params: Dictionary) -> void:
	if type == PHASE_BEGUN and play.runner.phases.has(play.runner.current):      # what he earned before the phase asked for it
		for cs in play.runner.phases[play.runner.current].get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				var a := Offers._ask(cb)
				if int(a.type) == Offers.EARNED and _earned(int(a.achievement)):
					_tell.call_deferred(Offers.EARNED, {"achievement": int(a.achievement)})
	if type in [Offers.EARNED, Offers.WORLD]:
		happened.call_deferred({"type": type, "achievement": int(params.get("achievement", -1)), "entered": int(params.get("world", -1))})
	if type == Offers.TALK or type == Offers.TALK_BEGUN:
		happened.call_deferred({"type": type, "talk": int(params.get("conversation", -1)), "marker": String(params.get("marker", ""))})


func _on_used(a: Dictionary) -> void:
	if not is_instance_valid(a.get("node")) or play.runner == null or not is_instance_valid(play.runner):
		return
	for id in open:
		for w in open[id].ways:
			for k in w.asks:
				# HYPOTHESIS: to use the one the offer names, with the thing in the bag, is to hand it over
				if int(k.type) == Offers.HANDED and int(k.item) > 0 and play.inventory != null and _is_it(play.runner, a, k) and PlayFacts.items_of(play.inventory).has(int(k.item)):
					play.runner._take_item(int(k.item))
					happened({"type": Offers.HANDED, "marker": String(k.marker), "actor": int(a.get("actor", -1)), "item": int(k.item)})
					return
				if int(k.type) in Offers.USES and _is_it(play.runner, a, k):
					happened({"type": int(k.type), "marker": String(k.marker), "actor": int(a.get("actor", -1))})
					return


# Whether that one is who or what the offer names.
func _is_it(r, a: Dictionary, ask: Dictionary) -> bool:
	return r.stands_at(a, String(ask.marker)) if String(ask.marker) != "" else int(ask.actor) > 0 and int(ask.actor) == int(a.get("actor", -1))


## The talks by which quests are taken of this one (quest_runner.gd _talks_of).
func talks_at(r, a: Dictionary) -> Array:
	var out := []
	for id in open:
		for w in open[id].ways:
			for k in w.asks:
				if int(k.type) in [Offers.TALK, Offers.TALK_BEGUN] and int(k.talk) > 0 and _is_it(r, a, k) and _counts(k) \
						and not out.any(func(o): return int(o.conv) == int(k.talk)):
					out.append({"conv": int(k.talk), "marker": String(k.marker), "quest": true, "offer": int(id)})
	for b in [beside, whispers, events]:
		for o in (b.talks_with(r, a) if b != null else []):
			if not out.any(func(x): return int(x.conv) == int(o.conv)):
				out.append(o)
	return out


## Where quests can be taken in the world that stands: [{quest, at, prio, type}]; one whose giver is hidden or not there is not told.
func places() -> Array:
	var out := []
	var r = play.runner
	var amb = _hero.get("ambient") if _hero != null and is_instance_valid(_hero) else null
	if r == null or not is_instance_valid(r) or amb == null or not is_instance_valid(amb):
		return out
	for id in open:
		for w in open[id].ways:
			for k in w.asks:
				if not (int(k.type) in [Offers.TALK, Offers.TALK_BEGUN] + Offers.USES):
					continue
				var at = null
				if String(k.marker) != "":
					if not r.markers.has(k.marker):
						continue
					at = r.markers[k.marker].position
				for a in amb.actors:
					if is_instance_valid(a.get("node")) and (a.node as Node3D).visible and not a.get("dead", false) \
							and (int(a.get("actor", -1)) == int(k.actor) if at == null else int(a.get("actor", -1)) == int(r.markers[k.marker].get("sno", -2)) \
							and (a.node as Node3D).position.distance_to(at) < r.OWN_MARKER):
						out.append({"quest": int(id), "at": (a.node as Node3D).position, "prio": int(open[id].prio), "type": int(k.type)})
						break
	return out


# The sets of those who can be asked for a quest in the lands the hero is in.
func _lay() -> void:
	var r = play.runner
	if not r.zones.is_valid() or not play.tiles.is_empty():
		return
	var lands: Array = r.zones.call()
	var mine: Dictionary = _laid.get(play.view.get_instance_id(), {})
	_laid = {play.view.get_instance_id(): mine}
	var sets := []
	for id in open:
		for w in open[id].ways:
			for k in w.asks:
				var of := int(String(k.marker).get_slice(":", 0)) if String(k.marker) != "" else -1
				if of > 0 and not mine.has(of) and not r.markers.has(k.marker) and lands.any(func(z): return String(k.set).begins_with(String(z) + " (")):
					mine[of] = true
					sets.append(of)
	for of in (beside.sets_for(lands) if beside != null else []):
		if not mine.has(of):
			mine[of] = true
			sets.append(of)
	if not sets.is_empty():
		play.lay_offers(sets)


## The hero takes the quest, at its phase `uid`.
func take(id: int, uid: int, why := "") -> void:
	var b := book()
	if b.is_empty() or not Ledger.state_of(b, id).is_empty():
		return
	var tracked := Ledger.tracked_of(b)
	Ledger.assign(b, id, uid)
	b.tracked = tracked
	open.erase(id)
	_key = []
	print("side play: quest %d %s is taken by %s, phase %d" % [id, String(Offers.all.get(id, {}).get("name", "")), why, uid])
	taken.emit(id)
	changed.emit()
	if Rules.flag("quests.side_tracks_new", true) and bool(Offers.all.get(id, {}).get("offered", false)):
		track(id)


## The quest goes on, the one in play waits: as soon as it can.
func track(id: int) -> void:
	_wanted = id if id != int(play.quest) else -1


func can_switch() -> bool:
	var r = play.runner
	return r != null and is_instance_valid(r) and int(r.current) >= 0 and not r.talking and play.tiles.is_empty() and not play._changing \
		and not (play.igc_player != null and is_instance_valid(play.igc_player) and bool(play.igc_player.get("playing"))) and not play._igc_pending


func _switch() -> void:
	if _wanted <= 0 or _reading or not can_switch():
		return
	var id := _wanted
	_wanted = -1
	if id == int(play.quest) or Ledger.state_of(book(), id).is_empty() and id != int(play.set_aside):
		return
	_reading = true
	var was: int = int(play.quest)
	var here: int = int(play.runner.world)
	Game.run_soon(play, func(): return play._read_plan(id, here), func(p: Dictionary):
		_reading = false
		if int(play.quest) != was or not can_switch():      # (a talk began meanwhile, or the quest in play is over)
			if int(play.quest) != id:
				_wanted = id
			return
		if p.has("error"):
			print("side play: quest %d cannot go on: %s" % [id, p.error])
			return
		play.runner.to_save()      # (writes where the one in play stands into the book)
		if not is_ours(was):
			play.set_aside = was
		if id == int(play.set_aside):
			play.set_aside = -1
		book()["tracked"] = id
		print("side play: quest %d goes on, %d waits" % [id, was])
		play.play_instead(p)
		changed.emit())


## The quest is given up: nothing of it is kept (QuestLog "AbandonQuestMessage"); it can be taken again. Not the campaign's.
func abandon(id: int) -> bool:
	if not Offers.all.has(id) or not (id in active()):
		return false
	if id == int(play.quest):
		if not can_switch() or int(play.set_aside) <= 0:
			return false
		var back: int = int(play.set_aside)
		track(back)
		await changed
		if int(play.quest) != back:
			return false
	_items_go(id)
	var act: Array = book().active
	for i in range(act.size() - 1, -1, -1):
		if int(act[i].quest) == id:
			act.remove_at(i)
	beside.look()
	for k in had.keys():
		if String(k).begins_with("%d:" % id):
			had.erase(k)
	_key = []
	print("side play: quest %d is given up" % id)
	changed.emit()
	return true


# The stronghold of the land the hero came into begins; out of it the campaign's quest goes on.
func _stronghold() -> void:
	if Rules.flag("quests.strongholds_won", false) or int(play._land) == _land or not can_switch():
		return
	_land = int(play._land)
	var s: Array = Offers.stronghold(_land)
	var quest: int = s[0]
	if quest > 0 and not _done().has(quest):
		if Ledger.state_of(book(), quest).is_empty():
			var of: int = quest
			Game.run_soon(play, func(): return Offers.Chains.start_phase(JSON.parse_string(Game.storage.record_json(of))), func(uid: int):
				take(of, uid, "coming into its land")
				track(of))
		else:
			track(quest)
	elif is_stronghold(int(play.quest)) and int(play.set_aside) > 0:
		track(int(play.set_aside))
