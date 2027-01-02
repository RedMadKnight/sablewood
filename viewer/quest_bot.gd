extends Node
# A player that is not there: goes through the campaign's quests one after another on foot, for finding what stops one.
#   the play scene's --bot                      (viewer/prologue.gd; with --quest=<id> from that quest on)
#   --bot-shots=<folder>                        a picture where he got stuck
#   --bot-films=<s>                             only so many seconds of a cutscene are watched
#   --bot-quests=<n>                            leaves after so many quests done
#   --bot-speed=<x>                             the game's clock runs so many times faster
#   --bot-points=<folder>                       a copy of his save at each phase (q<quest>_p<phase>.save), to go on from there
#
# He does only what a player can: walks (hero.gd go_to, as a click on the ground), uses doors and people (interact_with,
# as a click on them), strikes and uses skills and potions, picks a talk of a person's list. The quest runner is as in
# play (its `auto` is off): nothing is counted for him.
#
# Stuck: STUCK_AFTER s in one phase with no step nearer, no blow struck, no talk and nothing counted. He then says in the
# log what the phase waits for and what stands there ("bot: STUCK ..."), and tries again from another side. After TRIES
# he is helped, so the rest can be looked at too: carried to the place, then the phase is stood in for (quest_runner.gd
# _force_on). Each help is a fault to mend: "bot: HELP ...". At each quest's end, "bot: QUEST ..." sums it up.

const Rules = preload("res://viewer/rules.gd")
const SaveGame = preload("res://viewer/save_game.gd")
const TICK := 0.25
var STUCK_AFTER: float:
	get: return Rules.num("bot.stuck_seconds", 25.0)
var TRIES: int:
	get: return Rules.whole("bot.tries", 2)
var FOE_NEAR: float:       # m at which he turns on a foe on his way
	get: return Rules.num("bot.foe_near", 9.0)
var DRINK_AT: float:       # share of life under which he drinks
	get: return Rules.num("bot.drink_at", 0.45)

var play                   # prologue.gd
var shots := ""
var leave_after := 0
var takes := []            # --bot-takes=<quests>: side quests he goes for first, where their giver stands (side_play.gd)
var points := ""
var films := INF            # --bot-films=<s>: how much of a cutscene is watched; the rest is cut off
var _wait := 0.0
var _runner = null
var _uid := -2
var _still := 0.0          # s without anything gained
var mortal := false        # the hero can fall (--bot-mortal); else DevTools' godmode is on for this run (nothing is saved): the quests are tested, not his fencing
var _tried := 0
var _small_uid := -1     # of the small quest he follows
var _best := INF           # the nearest he has been to the present target
var _aim := Vector3.INF    # the present target
var _asked := 0.0          # s until the way is asked for again
var _counted := 0
var _foe = null
var _foe_life := 0.0
var _falls := 0            # in this phase
var _far_counted := false  # `_best` is a length of a far way
const KEPT_AFTER := 2      # falls in one phase after which he is no longer let fall there: the quests are tested, not his fencing
var _foe_still := 0.0
var _left_foes := {}       # foes he gave up on (node ids)
var _down := false
var _walked := 0.0
var _last := Vector3.INF
var _quest := -1
var _began := 0
var _sum := {}
var _done := 0
var _idle_told := 0.0
var _side := 0


func _say(s: String) -> void:
	print("bot: " + s)


func _blank() -> Dictionary:
	return {"stuck": 0, "carried": 0, "stood_in": 0, "deaths": 0, "helps": 0, "kills": 0, "phases": 0}


func _exit_tree() -> void:
	Rules.for_now("fight.godmode", null)


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_work(dt)
	Steps.part("the bot of the checks", t0)


const Steps = preload("res://viewer/frame_steps.gd")
func _work(dt: float) -> void:
	_wait -= dt
	if _wait > 0.0:
		return
	_wait = TICK
	_tick(TICK)


# What is left of a foe's life (life_of tells the whole of it).
func _life_left(hero, a: Dictionary) -> float:
	var whole: float = hero.ambient.life_of(a)
	return float(a.get("life", whole))


func _tick(dt: float) -> void:
	var r = play.runner
	if r == null or not is_instance_valid(r) or play.view == null or not is_instance_valid(play.view) or play.view.hero == null or not is_instance_valid(play.view.hero):
		_idle(dt, "no world stands")
		return
	var hero = play.view.hero
	if r != _runner:
		_runner = r
		_uid = -2
		r.choices.connect(_on_choices)
		r.finished.connect(_on_finished)
		if not hero.stopped_by.is_connected(_on_stopped):
			hero.stopped_by.connect(_on_stopped)
		if hero.get("combat") != null and not hero.combat.killed.is_connected(_on_killed):
			hero.combat.killed.connect(_on_killed)
	if int(r.quest_id) != _quest:
		_quest = int(r.quest_id)
		_began = Time.get_ticks_msec()
		_sum = _blank()
		_walked = 0.0
		_say("QUEST %d \"%s\" begins, %s in world %d" % [_quest, String(r.texts.get("Name", "?")), hero.position.snapped(Vector3.ONE * 0.1), int(r.world)])
	if int(r.current) != _uid:
		_uid = int(r.current)
		_sum.phases += 1
		_fresh()
		_tried = 0
		_left_foes.clear()
		_falls = 0
		if _uid >= 0:
			_keep_point(_quest, _uid)
	if _uid < 0:
		_idle(dt, "the quest is over")
		return
	if hero.get("combat") != null:
		Rules.for_now("fight.godmode", 0 if mortal else 2)      # the whole of it: no stun holds the test up
		if not mortal and not hero.down and hero.life_max > 0.0 and hero.life < hero.life_max:
			hero.life = hero.life_max
	if hero.down:
		if not _down:
			_down = true
			_sum.deaths += 1
			_say("fell at %s in phase %d" % [hero.position.snapped(Vector3.ONE * 0.1), _uid])
			# from the first fall in a phase on he is given his potions back, as a player would go and fetch them
			_falls += 1
			if play.get("inventory") != null:
				play.inventory.add_potions(int(play.inventory.potions_max))
				_say("HELP quest %d phase %d: potions refilled after fall %d" % [_quest, _uid, _falls])
		return
	if _down:
		_fresh()      # he sets out from the start again: it is not that he gets no nearer
	_down = false
	if _falls >= KEPT_AFTER and hero.life < hero.life_max:   # (said once, below)
		if _falls < 1000:
			_falls = 1000
			_sum.helps += 1
			_say("HELP quest %d phase %d: his life is kept up from now on, he fell %d times here" % [_quest, _uid, KEPT_AFTER])
		hero.life = hero.life_max
	if _last != Vector3.INF:
		_walked += minf(_last.distance_to(hero.position), 5.0)
	_last = hero.position
	if play.igc_player != null and is_instance_valid(play.igc_player) and play.igc_player.playing and float(play.igc_player.t) > films:
		_say("cuts the cutscene off at %.0f s" % float(play.igc_player.t))
		play.igc_player.stop()
		return
	if r.talking or not hero.controlled or not hero._crossing.is_empty():
		_idle(dt, "talking %s, controlled %s" % [r.talking, hero.controlled])
		return
	_idle_told = 0.0
	var got := 0
	for k in r.counts:
		got += int(r.counts[k])
	if got != _counted:
		_counted = got
		_fresh()
	if hero.life_max > 0.0 and hero.life < hero.life_max * DRINK_AT:
		hero.act("potion")
	_better(hero, dt)
	if hero.moving:
		_stands = 0.0
	_stands += dt
	if _stands > 40.0:
		_stands = 0.0
		var who = play.get("_followers")
		_say("stands 40 s at %s in phase %d: goal %s; those with him: %s" % [hero.position.snapped(Vector3.ONE * 0.1), _uid, str(_goal(hero, r).get("why", "none")),
			"" if who == null else str(who.out.values().map(func(f): return "asked %s" % f.asked if f.a == null or not is_instance_valid(f.a.get("node")) else "%d at %s, behind %s, held %s, seen %s, leading %s, errand %s" % [int(f.a.actor),
				(f.a.node as Node3D).position.snapped(Vector3.ONE * 0.1), f.get("behind", false), f.a.get("held", false), (f.a.node as Node3D).visible, f.a.get("leading", false), f.get("errand", "")]))])
	if _buy(r) or _fight(hero, r, dt) or _clear_way(hero, dt):
		return
	_walk(hero, r, dt)


var _stands := 0.0      # s he has not moved


func _fresh() -> void:
	_still = 0.0
	_best = INF
	_aim = Vector3.INF
	_asked = 0.0
	_side = 0


# Worn things that are all but broken give nothing: a player would go to a smith. They are repaired where he stands, for
# the smith's price; a help, said once in a phase.
const MEND_AT := 0.25
var _mended := ""

func _mend(inv) -> void:
	var smith = play.get("vendors")
	if inv == null or smith == null:
		return
	for slot in inv.equipped:
		var inst = inv.equipped[slot]
		if not (inst is Dictionary) or (inst as Dictionary).is_empty() or not smith.has_durability(inst) or smith.durability(inst) > MEND_AT:
			continue
		var cost := int(smith.repair_all_cost(inv))
		var why := String(smith.repair_all(inv))
		if why == "":
			inv.changed.emit()
			_say("HELP quest %d phase %d: his things repaired away from a smith for %d gold" % [_quest, _uid, cost])
		elif _mended != "%d:%d" % [_quest, _uid]:
			_say("his things want repair, %d gold: %s" % [cost, why])
		_mended = "%d:%d" % [_quest, _uid]
		return


# As a player between fights: a thing of the bag stronger than the worn one is put on, the skills' points are spent
# (first on what the bar holds), a skill learned takes a free place of the bar.
var _better_in := 0.0

func _better(hero, dt: float) -> void:
	_better_in -= dt
	if _better_in > 0.0 or hero.attack_target != null:
		return
	_better_in = 5.0
	var inv = play.inventory
	_mend(inv)
	# the bag near full: what is no better than the worn is thrown out (a player would go and sell it)
	if inv != null and play.items != null and inv.free_cells(inv.TAB_GEAR) < 4:
		var out := 0
		for i in inv.cells(inv.TAB_GEAR).size():
			var it: Dictionary = inv.cell(inv.TAB_GEAR, i)
			var s := _weakest(inv, it)
			if it.is_empty() or (s != "" and _worth(it) > _worth(inv.equipped.get(s, {}))):
				continue
			inv.remove(inv.TAB_GEAR, i)
			out += 1
		_say("the bag is full: %d things no better than the worn thrown out" % out)
	if inv != null and play.items != null:
		for i in inv.cells(inv.TAB_GEAR).size():
			var inst: Dictionary = inv.cell(inv.TAB_GEAR, i)
			var slot := _weakest(inv, inst)
			if slot == "" or inv.why_not(inst, slot) != "":
				continue
			var now: Dictionary = inv.equipped.get(slot, {})
			if not now.is_empty() and _worth(inst) <= _worth(now):
				continue
			if inv.equip_from(inv.TAB_GEAR, i, slot):
				_say("puts on %s (%s, item power %d)" % [String(inst.get("name", "?")), slot, int(_worth(inst))])
				break
	var sk = play.skills
	if sk == null or not sk.ready() or sk.points_left() <= 0:
		return
	var bar: Array = sk.bar()
	var pick: Dictionary = {}
	for n in sk.nodes:
		if int(n.get("id", 0)) != 0 and sk.can_buy(int(n.id)) == "" and (pick.is_empty() or int((n.reward as Dictionary).get("power", 0)) in bar):
			pick = n
	if not pick.is_empty() and sk.buy(int(pick.id)):
		_better_in = 0.0
		var power := int((pick.reward as Dictionary).get("power", 0))
		_say("learns node %d (power %d), %d points left" % [int(pick.id), power, sk.points_left()])
		if int(pick.reward.get("type", -1)) == 0 and power > 0 and not (power in bar) and bar.has(0):
			sk.assign(power, bar.find(0))


# Of the slots a thing may go into the one that holds the least: the second ring and the second hand get their turn too.
func _weakest(inv, inst: Dictionary) -> String:
	var best := ""
	for s in (inv.slots_for(inst) if not inst.is_empty() else []):
		if best == "" or _had(inv, s) < _had(inv, best):
			best = s
	return best


func _had(inv, slot: String) -> float:
	var worn: Dictionary = inv.equipped.get(slot, {})
	return -1.0 if worn.is_empty() else _worth(worn)


# Its item power, then its quality.
func _worth(inst: Dictionary) -> float:
	return float(play.items._power_of(inst)) + 0.01 * float(inst.get("quality", 0))


# Nothing can be done now (a cutscene, a talk, a world being read): said when it lasts.
func _idle(dt: float, why: String) -> void:
	var before := _idle_told
	_idle_told += dt
	if int(before / 60.0) != int(_idle_told / 60.0):
		_say("waits %d s: %s" % [int(_idle_told), why])


# ---- the fight ----

# The callbacks that lead on and are not had yet, those of the set nearest to its end first.
# With `beside`: then what is shown to the player beside them (the gate of the world a phase waits to be entered).
func _wanted(r, beside := false) -> Array:
	var sets := []
	var uid: int = _uid if r == play.runner else int(r.current)      # (a small quest's runner has a phase of its own)
	if not r.phases.has(uid):
		return []
	var into_world: bool = r._wanted_world(uid) > 0
	var for_item: bool = r.phases[uid].get("arCallbackSets", []).any(func(cs): return cs.get("arCallbacks", []).any(func(c): return _type(c) == 18 and int(r.counts.get(int(c.dwUID), 0)) == 0))
	# what a counter (event 42) counts leads on as the counter does, as long as that wants more
	var counted := func(c):
		var sum: Dictionary = r._sum_of(c)
		return not sum.is_empty() and int(r.counts.get(int(sum.dwUID), 0)) < int(sum.get("nNeeded", 1))
	var ends: bool = int(r.phases[uid].get("dwFlags", 0)) & r.Chains.ENDS != 0      # its sets lead out of the quest (767300 phase 22: a talk, not shown)
	for cs in r.phases[uid].get("arCallbackSets", []):
		var open := []
		for cb in cs.get("arCallbacks", []):
			if int(r.counts.get(int(cb.dwUID), 0)) < int(cb.get("nNeeded", 1)):
				open.append(cb)
		if not open.is_empty():
			var leads: bool = ends or not (cs.get("ptLink", []) as Array).is_empty() or open.any(counted)
			var shown := open.any(func(c): return int(c.get("eIndicatorType", -1)) == 2)
			# (a gate beside "enter the world W" is not shown itself: the mark is on that)
			if beside and not shown and not leads and not open.any(func(c): return _type(c) == 32 and (into_world or for_item)):
				continue
			sets.append({"cbs": open, "rank": (0 if leads else 100) + (0 if shown else 10) + open.size()})
	sets.sort_custom(func(a, b): return a.rank < b.rank)
	var out := []
	for s in sets:
		if int(s.rank) >= 100 and not out.is_empty() and not beside:
			break        # what does not lead on is left alone while something does
		out.append_array(s.cbs)
	return out


# Which way to evade a blow from `foe`: back from it, or as near to that as keeps him in the level area whose leaving (72)
# begins the fight anew (the ashen refuge of Valtha, 1032731: evading over its edge he gave her her whole life back). ZERO: none.
const EVADE_ROOM := [3.0, 6.0, 9.0]
func _evade_way(r, hero, foe: Vector3) -> Vector3:
	var away: Vector3 = hero.position - foe
	away.z = 0.0
	away = away.normalized() if away.length() > 0.1 else Vector3(cos(hero.rotation.z), sin(hero.rotation.z), 0)
	var kept := []
	for who in [r, _small(r)]:
		if who == null or not who.phases.has(who.current):
			continue
		for cs in who.phases[who.current].get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				if _type(cb) != 72:
					continue
				for f in cb.tScriptMessageMap.get("arEventFilters", []):
					for pf in f.get("pMessageFilter", []):
						if pf is Dictionary and pf.has("snoLevelArea") and int(r._sno(pf.snoLevelArea)) > 0:
							kept.append(int(r._sno(pf.snoLevelArea)))
	if kept.is_empty():
		return away
	for turn in [0.0, 0.8, -0.8, 1.6, -1.6, 2.4, -2.4]:
		var way := away.rotated(Vector3.BACK, turn)
		if EVADE_ROOM.all(func(m): return play._areas_of(hero.position + way * m).any(func(area): return int(area) in kept)):
			return way
	return Vector3.ZERO


# The runner of a small quest the phase waits to be done (event 41); null when there is none under way.
func _small(r):
	if r.get("side") == null or not is_instance_valid(r.side):
		return null
	for cb in _wanted(r):
		if _type(cb) != 41:
			continue
		for f in cb.tScriptMessageMap.get("arEventFilters", []):
			for pf in f.get("pMessageFilter", []):
				if pf is Dictionary and pf.has("snoQuest"):
					var s = r.side.sides.get(r._sno(pf.snoQuest))
					if s != null and is_instance_valid(s) and int(s.current) >= 0:
						return s
	if _wanted(r).all(func(cb): return _type(cb) == 36):      # its end stands beside the message that leads on (1573729, phase 168)
		for s in r.side.sides.values():
			if is_instance_valid(s) and int(s.current) >= 0:
				return s
	return null


func _type(cb: Dictionary) -> int:
	return int(cb.get("tScriptMessageMap", {}).get("eEventType", -1))


func _is_foe(hero, a: Dictionary) -> bool:
	return hero.ambient.harmable(a) and (a.has("breaks") or a.get("player") != null) and float(hero.ambient.life_of(a)) > 0.0 \
		and not (a.has("life_floor") and float(a.life_floor) > 0.0 and float(a.get("life", a.life_floor + 1.0)) <= float(a.life_floor)) \
		and not (hero.combat.monster(int(a.get("actor", -1))) as Dictionary).is_empty()


# What keeps him from turning on `a`, for the log.
func _why_not(hero, a: Dictionary) -> String:
	if not hero.ambient.harmable(a):
		return "not to be harmed"
	if not _is_foe(hero, a):
		return "no foe"
	if hero.combat.barred(a, hero.position):
		return "barred at %s" % hero.combat._bar_at
	if not _who_may_fight(hero).any(func(o): return is_same(o, a)):
		return "not among those who fight"
	return "left alone" if _left_foes.has((a.node as Node3D).get_instance_id()) else "a foe"


# The foe to turn on: one the phase asks for, wherever it stands; else one near.
const FOE_FAR := 400.0

func _choose_foe(hero, r):
	var kills := []
	var lives := []
	var groups := []
	var small = _small(r)
	var of_small: Array = _wanted(small) if small != null else []
	for cb in _wanted(r) + of_small:
		if _type(cb) == 0:
			kills.append([small if cb in of_small else r, cb])      # (its linked markers are known to its own runner: any foe was Valtha to the main one)
		elif _type(cb) == r.LIFE_WITHIN and r._actor_of(cb) > 0:      # (to be beaten down to a share of his life)
			lives.append(r._actor_of(cb))
		elif _type(cb) in r.GROUP_FELL:
			for f in cb.tScriptMessageMap.get("arEventFilters", []):
				for pf in f.get("pMessageFilter", []):
					if pf is Dictionary and pf.has("gbidActorGroup"):
						groups.append(pf.gbidActorGroup)
	var best = null
	var best_d := INF
	for a in _who_may_fight(hero):
		if not is_instance_valid(a.get("node")):
			continue
		var d: float = (a.node as Node3D).position.distance_to(hero.position)
		if d > FOE_FAR:      # (one that calls others, put at the world's middle 1.8 km away: he stood still for it)
			continue
		# one left alone is tried again once he has come half as near as he was then (a way has opened)
		if d > float(_left_foes.get((a.node as Node3D).get_instance_id(), INF)) * 0.5:
			continue
		# one who calls others goes before them, else he fights those it calls without end
		var caller: bool = hero.combat.comes_first(a, d)
		var rank := d - (1000.0 if caller else 0.0)
		if rank >= best_d or d > FOE_NEAR and not caller and kills.is_empty() and lives.is_empty() and groups.is_empty() or not _is_foe(hero, a) or hero.combat.barred(a, hero.position):
			continue
		# a thing that strikes nobody (the wagon of corpses 1965962, 290,000 lives; the brambles of 2401326 round the corpse with
		# the key) is left alone unless the phase asks for it, it shuts his way (_on_stopped) or he has got nowhere without
		var idle_thing: bool = _tried == 0 and not caller and (hero.combat.monster(int(a.get("actor", -1))).get("attack", {}) as Dictionary).is_empty()
		if (d > FOE_NEAR or idle_thing) and not caller:
			# (its groups are in records, read while the worker is free; its marker and kind are known without: the cauldrons of
			# 2014568 were asked for by their markers, and he stood by them as long as the worker had anything to do)
			if not a.has("actor_groups") and not Game.busy:
				a["actor_groups"] = r._groups_of(a)
			var g: Array = a.get("actor_groups", [])
			var asked := int(a.actor) in lives or groups.any(func(x): return g.has(x)) or kills.any(func(k):
				return k[0]._matches(k[1].tScriptMessageMap, {"actor": int(a.actor), "family": int(hero.combat.monster(int(a.actor)).get("family", -1)), "groups": g, "marker": r._placed_by(a)}))
			if not asked:
				continue
		best = a
		best_d = rank
	return best


var _foe_far := INF
var _foe_asked := 0.0
var _foe_to := Vector3.INF
const FOE_WALK := 8.0        # m
const FOE_FLOOR := 2.5       # m up or down

func _fight(hero, r, dt: float) -> bool:
	if hero.get("combat") == null or hero.ambient == null:
		return false
	if _foe != null and (not is_instance_valid(_foe.get("node")) or not _is_foe(hero, _foe)):
		_foe = null
	if _foe == null:
		_foe = _choose_foe(hero, r)
		if _foe == null:
			hero.hold_attack = false
			return false
		_foe_life = _life_left(hero, _foe)
		_foe_far = hero.position.distance_to((_foe.node as Node3D).position)
		_foe_still = 0.0
		hero.interact_with = null
	var life := _life_left(hero, _foe)
	var far: float = hero.position.distance_to((_foe.node as Node3D).position)
	if life < _foe_life or far < _foe_far - 2.0:      # (a blow struck, or nearer than ever)
		_foe_life = life
		_foe_far = minf(_foe_far, far)
		_foe_still = 0.0
		_still = 0.0
	else:
		_foe_still += dt * (0.25 if hero.moving else 1.0)      # (the way to it may be long)
	if _foe_still > STUCK_AFTER:
		var n: Node3D = _foe.node
		_say("STUCK on a foe: actor %d (%s) at %s, %.1f m away, life %.0f: left alone" % [int(_foe.actor), String(r.storage.sno_info(int(_foe.actor)).get("name", "?")),
			n.position.snapped(Vector3.ONE * 0.1), n.position.distance_to(hero.position), life])
		_sum.stuck += 1
		_left_foes[n.get_instance_id()] = n.position.distance_to(hero.position)
		_foe = null
		hero.hold_attack = false
		hero.attack_target = null
		return true
	# a heavy blow about to land (a brute's slam) is evaded, as a player would
	if hero.evade_block() == "":
		for a in _who_may_fight(hero):
			var f = a.get("fight")
			if not (f is Dictionary) or String(f.get("state", "")) != "swing" or not (f.get("atk") is Dictionary) or float(f.get("blow", -1.0)) < 0.0 or float(f.blow) > 0.25 \
					or not is_instance_valid(a.get("node")) or (a.node as Node3D).position.distance_to(hero.position) > float(f.atk.reach) + 2.0:
				continue
			if hero.combat.stats.monster_damage(float(f.atk.scalar), int(hero.level)) > float(hero.life_max) * 0.3:
				var way := _evade_way(r, hero, (a.node as Node3D).position)
				if way == Vector3.ZERO or not hero.evade_wanted():
					continue
				hero.evade(way)
				return true
	# one that is far, or on another floor, is walked to first, as a player would: a chase takes no climb (hero.gd _ask_way)
	var to: Vector3 = (_foe.node as Node3D).position - hero.position
	if not hero._in_reach(_foe) and (Vector2(to.x, to.y).length() > FOE_WALK or absf(to.z) > FOE_FLOOR):
		hero.hold_attack = false
		hero.attack_target = null
		_foe_asked -= dt
		if hero._crossing.is_empty() and _foe_asked <= 0.0 and (not hero.moving or _foe_to.distance_to((_foe.node as Node3D).position) > 2.0):
			_foe_asked = 1.0
			_foe_to = (_foe.node as Node3D).position
			hero.go_to(_foe_to, true)      # (true: by the world's map where what stands does not lead there)
		elif hero.moving and not hero._way_waits and hero._way_to.distance_to(_foe_to) < 0.1 and not (hero.path as PackedVector3Array).is_empty() \
				and (hero.path as PackedVector3Array)[-1].distance_to(_foe_to) > FOE_WALK:
			# no way leads to it: on the street under the roofs of Caldeum, where the escort's blows on it passed for his own, he went to
			# and fro at the ladder's head
			_say("no way to the foe %d at %s, only to %.1f m from it: left alone" % [int(_foe.actor), _foe_to.snapped(Vector3.ONE * 0.1), (hero.path as PackedVector3Array)[-1].distance_to(_foe_to)])
			_left_foes[(_foe.node as Node3D).get_instance_id()] = far
			_foe = null
			_asked = 0.0
		return true
	hero.hold_attack = true
	if hero._in_reach(_foe) and hero.attacking <= 0.0:
		for slot in hero.skills.size():
			if hero.skill_block(slot) == "":
				hero.act("skill%d" % (slot + 1))
				return true
	if hero.attack_target != _foe:
		hero.attack_target = _foe
	return true


# ---- what stands in his way ----
# A closed door is used and a thing that breaks is struck, as the player clicks them.
var _in_way = null
var _in_way_for := 0.0

func _on_stopped(a: Dictionary) -> void:
	# a living barricade is the foe to beat now, whoever stands behind it
	if a.has("box") and _is_foe(_runner.hero, a):
		_foe = a
		_foe_life = INF
		_foe_far = INF
		_foe_still = 0.0
		return
	_in_way = a
	_in_way_for = 0.0


func _clear_way(hero, dt: float) -> bool:
	if _in_way == null:
		return false
	var a: Dictionary = _in_way
	var door: bool = a.get("door", false)
	# a door still ahead: he walks on to it (the way ends there)
	if door and is_instance_valid(a.get("node")) and not a.get("opened", false) and hero.moving \
			and Vector2(hero.position.x - a.node.position.x, hero.position.y - a.node.position.y).length() > hero.ambient.interact_distance(a):
		return false
	_in_way_for += dt
	if not is_instance_valid(a.get("node")) or _in_way_for > 5.0 or (a.get("opened", false) if door else not hero.ambient.harmable(a)):
		if _in_way_for > 5.0:
			_say("what stands in the way stays: %s %d (%s) at %s%s" % ["door" if door else "thing", int(a.get("actor", -1)), String(_runner.storage.sno_info(int(a.get("actor", -1))).get("name", "?")),
				"%s, he at %s, life %.0f" % [(a.node as Node3D).position.snapped(Vector3.ONE * 0.1) if is_instance_valid(a.get("node")) else "?", hero.position.snapped(Vector3.ONE * 0.1), float(hero.ambient.life_of(a))], ", not one the player may open" if door and not hero.ambient.operable(int(a.actor)) else ""])
		_in_way = null
		hero.hold_attack = false
		_asked = 0.0
		return false
	if door:
		if fmod(_in_way_for, 1.0) < dt:   # (whatever he was on his way to use: that comes after)
			hero.interact_with = a
			if not hero._use_if_near():
				hero.go_to((a.node as Node3D).position)
	else:
		hero.hold_attack = true
		if hero.attack_target == null:
			hero.attack_target = a
	return true


# A shop opened for him: what the phase wants bought is bought, by the shop's own row, then it is closed.
func _buy(r) -> bool:
	if r.shop == null or not r.shop.is_open():
		return false
	for inst in r.vendors.quest_goods(int(r.shop.actor), int(r.hero.get("level")), r.inventory):
		if inst.has("bot_tried"):
			continue
		inst["bot_tried"] = true
		var why: String = r.vendors.buy(int(r.shop.actor), inst, r.inventory)
		_say("buys item %d for %d: %s" % [int(inst.sno), int(inst.price), why if why != "" else "done"])
		if why == "":
			r.shop.bought.emit(inst)
			return true
	r.shop.close()
	return true


# ---- the way ----

# What he goes for now: {at, actor (an entry to use, or null), why}; {} when nothing in the scene says where.
func _goal(hero, r) -> Dictionary:
	if not takes.is_empty() and r == play.runner and play.side_play != null:
		for m in play.side_play.places():
			if int(m.quest) in takes:
				for a in hero.ambient.actors:
					if is_instance_valid(a.get("node")) and (a.node as Node3D).position == m.at:
						return {"at": m.at, "actor": a, "why": "who offers quest %d" % int(m.quest)}
	if int(r._led_uid) == _uid and r._led is Dictionary and is_instance_valid(r._led.get("node")):
		return {"at": (r._led.node as Node3D).position, "actor": null, "why": "follows the one who leads", "keep": 3.0}
	var small = _small(r) if r == play.runner else null
	if small != null:
		var g := _goal(hero, small)
		if not g.is_empty():
			return g
	if r.get("escort") != null and r.escort.goes:
		return {"at": r.escort.at, "actor": null, "why": "with what goes its way", "keep": 3.0}
	var wanted := _wanted(r, true)
	for cb in wanted:
		var type := _type(cb)
		var mk: String = r._marker_of(cb)
		if type == 84 and int(cb.get("unk_9c1ea4f", 0)) > 0:      # (a mark for another callback: the portal's stands 2.4 m before it: 589546, phase 325)
			for o in wanted:
				if int(o.get("dwUID", -1)) == int(cb.unk_9c1ea4f) and _type(o) != 84 and r.markers.has(r._marker_of(o)):
					cb = o
					type = _type(o)
					mk = r._marker_of(o)
					break
		if r.target_key == r.FOE_KEY:      # (the places on the way are behind him)
			return {"at": r.target, "actor": null, "why": "where the next foe stands"}
		if mk != "" and r.markers.has(mk):
			var at: Vector3 = r.markers[mk].position
			if r._walkers.has(mk) and is_instance_valid(r._walkers[mk].get("node")):      # he is on his way: after him
				return {"at": (r._walkers[mk].node as Node3D).position, "actor": null, "why": "follows %s" % String(r.markers[mk].name), "keep": 3.0}
			if type in [10, 11, 23, 32, 78, 83, 84]:      # (10: a talk begun, shown for the talk itself: 577797, phase 43)
				return {"at": at, "actor": _actor_at(hero, r, mk), "why": "%d at %s" % [type, String(r.markers[mk].name)], "use": true}
			if type == r.LEFT_MARKER and r.is_at(r.markers[mk], hero.position):      # the place is to be left, not come to (2401324, phase 3)
				return {"at": _out_of(hero, r, cb, mk), "actor": null, "why": "out of %s" % String(r.markers[mk].name)}
			return {"at": at, "actor": null, "why": "%d at %s" % [type, String(r.markers[mk].name)]}
		if type in r.TALKS and mk == "" and hero.ambient != null:      # a talk with one told by his kind alone (Donan at the tomb: 809146, phase 145)
			for a in hero.ambient.actors:
				if int(a.get("actor", -1)) == r._actor_of(cb) and is_instance_valid(a.get("node")) and (a.node as Node3D).visible and hero.ambient.usable(a, hero.talk_spots):
					return {"at": (a.node as Node3D).position, "actor": a, "why": "a talk with %d" % int(a.actor), "use": true}
		if (type == 0 or type in r.GROUP_FELL or type == r.LIFE_WITHIN) and mk == "":
			var foe = _asked_foe(hero, r, cb)      # before the levers and doors that lead on to no phase
			if foe != null:
				return {"at": (foe.node as Node3D).position, "actor": null, "why": "%d: %d" % [type, int(foe.actor)]}
	if r.has_method("switches_left"):      # a small quest's linked switches: the nearest he has not used
		var left: Array = r.switches_left()
		left.sort_custom(func(a, b): return (a as Vector3).distance_squared_to(hero.position) < (b as Vector3).distance_squared_to(hero.position))
		if not left.is_empty():
			var thing = null
			for a in (hero.ambient.actors if hero.ambient != null else []):
				if is_instance_valid(a.get("node")) and (a.node as Node3D).position.distance_to(left[0]) <= 1.0 and hero.ambient.usable(a, hero.talk_spots):
					thing = a
			return {"at": left[0], "actor": thing, "why": "a linked switch", "use": true}
	if r.has_method("waits") and r.target == Vector3.INF:      # a small quest's trigger to be reached: the nearest of them
		var to = null
		for w in r.waits():
			if bool(w.ahead) and int(w.type) in r.REACHES and w.at is Vector3 and (to == null or hero.position.distance_to(w.at) < hero.position.distance_to(to)):
				to = w.at
		if to != null:
			return {"at": to, "actor": null, "why": "a small quest's place"}
	if r.target != Vector3.INF:
		# a shut door right there is used first, as a player would click it (the way out of the Temple of the Primes)
		var shut = null
		for a in (hero.ambient.actors if hero.ambient != null else []):      # (none yet in a world just come into)
			if a.get("door", false) and not a.get("opened", false) and is_instance_valid(a.get("node")) and (a.node as Node3D).visible \
					and (a.node as Node3D).position.distance_to(r.target) <= 1.0 and hero.ambient.usable(a, hero.talk_spots):
				shut = a
		return {"at": r.target, "actor": shut, "why": "the phase's target"}
	if r._outer_target and not play.tiles.is_empty():
		for p in play.tiles.portals:
			if p.get("position") is Vector3:
				return {"at": p.position, "actor": null, "why": "the way out"}
	return {}


# Where he goes to leave the place `mk`: to the first place of the phase that leaving it leads to, else to the nearest ground outside.
func _out_of(hero, r, cb: Dictionary, mk: String) -> Vector3:
	for cs in r.phases[r.current].get("arCallbackSets", []):
		if not (cs.get("arCallbacks", []) as Array).any(func(c): return int(c.get("dwUID", -1)) == int(cb.get("dwUID", -2))):
			continue
		for l in cs.get("ptLink", []):
			for next in r.phases.get(int(l.get("dwDestinationPhaseUID", -1)), {}).get("arCallbackSets", []):
				for c in next.get("arCallbacks", []):
					var to: String = r._marker_of(c)
					if r.markers.has(to) and not r.is_at(r.markers[mk], r.markers[to].position):
						return r.markers[to].position
	for far in [4.0, 8.0, 12.0, 16.0, 24.0]:
		for i in 8:
			var p: Vector3 = hero.position + Vector3(far, 0, 0).rotated(Vector3(0, 0, 1), TAU * i / 8)
			var floor_ = Game.storage.nav_floor(p, 3.0) if not r.is_at(r.markers[mk], p) else null
			if floor_ != null:
				return floor_
	return r.markers[mk].position


# Those of the actors who may fight (combat.gd's own list): thousands of props stand beside them in Hell.
static func _who_may_fight(hero) -> Array:
	return hero.combat.fighters() if hero.get("combat") != null and hero.combat.has_method("fighters") else hero.ambient.actors


# The nearest foe whose death a callback asks for by its kind or its group, near or far; null when none stands.
func _asked_foe(hero, r, cb: Dictionary):
	var groups := []
	for f in cb.tScriptMessageMap.get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if pf is Dictionary and pf.has("gbidActorGroup"):
				groups.append(pf.gbidActorGroup)
	var best = null
	var best_d := INF
	for a in _who_may_fight(hero):
		if not is_instance_valid(a.get("node")):
			continue
		var d: float = (a.node as Node3D).position.distance_to(hero.position)
		if d >= best_d or not _is_foe(hero, a):
			continue
		if not a.has("actor_groups"):
			if Game.busy:
				continue
			a["actor_groups"] = r._groups_of(a)
		var g: Array = a.actor_groups
		if (_type(cb) == r.LIFE_WITHIN and r._actor_of(cb) == int(a.actor)) or (_type(cb) in r.GROUP_FELL and groups.any(func(x): return g.has(x))) or (_type(cb) == 0 and r._matches(cb.tScriptMessageMap,
				{"actor": int(a.actor), "family": int(hero.combat.monster(int(a.actor)).get("family", -1)), "groups": g, "marker": r._placed_by(a)})):
			best = a
			best_d = d
	return best


# The actor at a marker one can use, as the quest finds it (quest_runner.gd stands_at).
func _actor_at(hero, r, mk: String):
	var best = null
	var best_d := INF
	var at: Vector3 = r.markers[mk].position
	for a in hero.ambient.actors:
		if not is_instance_valid(a.get("node")) or not (a.node as Node3D).visible:
			continue
		# (of two on one spot the marker's own: the ship's planks and the switch they become)
		var d: float = (a.node as Node3D).position.distance_to(at) + (0.0 if int(a.get("actor", -1)) == int(r.markers[mk].get("sno", -1)) else 0.5)
		if d < best_d and r.stands_at(a, mk):
			best_d = d
			best = a
	if best == null:
		for a in hero.ambient.spot_things:
			if hero.ambient.usable(a, hero.talk_spots) and r.stands_at(a, mk):
				return a
	return best


const THERE := 1.0         # m: nearer to a place than this he is there
const TROD := 6.0          # m: the squares he has been in on his way to a goal
var _trod := {}


func _walk(hero, r, dt: float) -> void:
	# (a countdown is sat out; someone who walks to a place has time to come there)
	# (the small quest beside it: its countdown too, and each of its phases is a step on)
	var small = _small(r) if r == play.runner else null
	var its := int(small.current) if small != null else -1
	if its != _small_uid:
		_small_uid = its
		_still = 0.0
		_tried = 0
	_still += 0.0 if r.counting_down() or small != null and small.counting_down() else dt * (0.25 if not r._walkers.is_empty() else 1.0)
	_asked -= dt
	# one who goes first is let go first, and a gate is given time to open (a player would)
	var guides = play.get("_followers")
	if guides != null and is_instance_valid(guides) and guides.is_behind(hero):
		_still = 0.0
		hero.path = PackedVector3Array()
		hero.far_target = Vector3.INF
		return
	var g := _goal(hero, r)
	if g.is_empty():
		if _still > STUCK_AFTER:
			_stuck(hero, r, g)
		return
	var at: Vector3 = g.at
	if _aim == Vector3.INF or _aim.distance_to(at) > 2.0:
		_aim = at
		_best = INF
		_asked = 0.0
		_trod.clear()
	var d: float = hero.position.distance_to(at)
	if play._changing:
		_still = 0.0        # he went into a way: the world behind it is being read
	if hero.far_target != Vector3.INF and not hero._far_way.ready and Game.busy:
		_still = 0.0        # the map of the way is being read
	if hero.far_target != Vector3.INF and not hero.moving and hero.far_ahead != Vector3.INF and Game.busy and hero.chunks.chunk_missing_at(hero.far_ahead):
		_still = 0.0        # he waits for the scene ahead
	if hero.far_target != Vector3.INF and hero._far_way.ready:   # a far goal: how much of the way there is left
		var i: int = hero._far_way.near(Vector2(hero.position.x, hero.position.y))
		if i >= 0:
			d = maxf(d, float(hero._far_way.route.size() - i) * 1.5)
			if _best == INF or not _far_counted:
				_best = d + 2.0
	_far_counted = hero.far_target != Vector3.INF
	if d < _best - 1.0:
		_best = d
		_still = 0.0
	# a way round leads away from the goal for a while (the road past (-889, -317) in 485695, phase 230): ground he has not
	# trodden on this way is a step on too, and there is only so much of it
	var trod := Vector2i(floori(hero.position.x / TROD), floori(hero.position.y / TROD))
	if hero.moving and not _trod.has(trod):
		_trod[trod] = true
		_still = 0.0
	if g.has("keep") and d < float(g.keep):
		return
	# he stands there and waits for what is to come: no way is asked for (one asked every second and a half from a place with no
	# way out of it took a second each: half of all the stalls of 578010 phase 93). When nothing comes, once more from aside.
	if d < THERE and g.get("actor") == null and g.why != "the way out" and _still < STUCK_AFTER * 0.5:
		return
	if _asked <= 0.0 and not hero.moving:
		_asked = 1.5
		if g.why == "the way out" and not play._way_out_armed and d < 4.0:
			_side += 1      # he came in by it: a few metres off first, as a player would
			hero.go_to(hero.position + Vector3(cos(_side * 2.4), sin(_side * 2.4), 0) * 5.0)
		elif g.get("actor") != null:
			hero.interact_with = g.actor
			if hero._use_if_near():
				_asked = 4.0
			else:
				hero.go_to(hero.ambient.place_of(g.actor), true)   # (he stands in the world in play, near or far)
		else:
			hero.go_to(at, r.target_world > 0 and r.target_world == int(play.view.auto_world))
	if _still > STUCK_AFTER:
		_stuck(hero, r, g)


# ---- stuck ----

func _stuck(hero, r, g: Dictionary) -> void:
	_tried += 1
	_sum.stuck += 1
	_say("STUCK quest %d phase %d \"%s\", try %d: hero %s, goal %s" % [_quest, _uid, r.header(), _tried, hero.position.snapped(Vector3.ONE * 0.1),
		"none" if g.is_empty() else "%s %s, %.1f m away%s" % [g.why, (g.at as Vector3).snapped(Vector3.ONE * 0.1), hero.position.distance_to(g.at),
			"" if not g.get("use", false) else ", nobody stands there" if g.actor == null else ", actor %d there" % int(g.actor.actor)]])
	if _tried == 1:
		for cs in r.phases[_uid].get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				_say("  %s event %d, %d of %d, marker %s, world %d, filters %s" % ["leads on:" if not (cs.get("ptLink", []) as Array).is_empty() else "beside:  ", _type(cb),
					int(r.counts.get(int(cb.dwUID), 0)), int(cb.get("nNeeded", 1)), r._marker_of(cb), r._sno(cb.get("snoWorld")), _filters(cb)])
		_tell_ground(hero)
		_tell_foes(hero, r)
		_picture()
	if _tried <= TRIES:
		# another side: a few metres off, then the way anew
		_still = 0.0
		_best = INF
		_side += 1
		var turn := Vector3(cos(_side * 2.4), sin(_side * 2.4), 0) * 5.0
		hero.go_to(hero.position + turn)
		_asked = 3.0
		return
	_still = 0.0
	if _tried == TRIES + 1 and not g.is_empty() and hero.position.distance_to(g.at) > 4.0:
		var f = r.storage.nav_floor((g.at as Vector3) + Vector3(0, 0, 0.5), 8)
		_sum.carried += 1
		_say("HELP quest %d phase %d: carried %.1f m to %s" % [_quest, _uid, hero.position.distance_to(g.at), (f if f != null else g.at).snapped(Vector3.ONE * 0.1)])
		hero._drop_way()
		hero.position = f if f != null else g.at
		_best = INF
		return
	_sum.stood_in += 1
	_say("HELP quest %d phase %d: stood in for" % [_quest, _uid])
	_tried = 0
	r._force_on(_uid)


# The walk grid 8 m round the hero, half a metre a sign, north up: "@" he, "o" floor he may stand on, "B" one with a body on
# it, "#" solid at his breast, "=" neither (closed by the map's mask, or no floor).
func _tell_ground(hero) -> void:
	var store = hero.get("storage")
	if store == null or not store.has_method("nav_column"):
		return
	var at: Vector3 = hero.position
	_say("  ground round %s:" % at.snapped(Vector3.ONE * 0.1))
	for y in range(16, -17, -1):
		var row := ""
		for x in range(-16, 17):
			var p := at + Vector3(x, y, 0) * 0.5
			var column: String = store.nav_column(p, 3, 3)
			if x == 0 and y == 0:
				row += "@"
			elif "s" in column:
				row += "B" if hero._body_at(p, 0.0) != null else "o"
			else:
				row += "#" if store.nav_column(p + Vector3(0, 0, 1.0), 0, 0) == "#" else "="
		_say("  |%s|" % row)


# Who the phase wants dead: each marker of the group it names and the actor that stands for it.
func _tell_foes(hero, r) -> void:
	for cb in (_wanted(r) if not Game.busy else []):
		if not (_type(cb) in r.GROUP_FELL) and _type(cb) != 0:
			continue
		for f in cb.tScriptMessageMap.get("arEventFilters", []):
			for pf in f.get("pMessageFilter", []):
				if not (pf is Dictionary) or not pf.has("gbidActorGroup"):
					continue
				_say("  of the group %s: %d alive" % [pf.gbidActorGroup, r.group_living(pf.gbidActorGroup).size()])
	for a in hero.ambient.actors:
		if is_instance_valid(a.get("node")) and (a.node as Node3D).position.distance_to(hero.position) < 6.0:
			_say("  close: %d at %s, seen %s, held %s, away %s" % [int(a.get("actor", -1)), (a.node as Node3D).position.snapped(Vector3.ONE * 0.1), (a.node as Node3D).visible, a.get("held", false), a.keys().filter(func(k): return a[k] is bool and a[k])])
		if is_instance_valid(a.get("node")) and int(a.get("actor", -1)) > 0 and (a.node as Node3D).position.distance_to(hero.position) < 60.0:
			var foe: Dictionary = hero.combat.monster(int(a.actor)) if hero.get("combat") != null else {}
			if not foe.is_empty():
				_say("  near: %d %s (%s) at %s, seen %s, held %s, dead %s, life %.0f, groups %s" % [int(a.actor), String(r.storage.sno_info(int(a.actor)).get("name", "?")), _why_not(hero, a),
					(a.node as Node3D).position.snapped(Vector3.ONE * 0.1), (a.node as Node3D).visible, a.get("held", false), a.get("dead", false), _life_left(hero, a), r._groups_of(a)])


# The save of a phase's beginning, once the play scene has written it.
func _keep_point(quest: int, uid: int) -> void:
	if points == "" or SaveGame.current == "":
		return
	await get_tree().create_timer(1.5, true, false, true).timeout
	if quest != _quest or uid != _uid:
		return
	DirAccess.make_dir_recursive_absolute(points)
	var e := DirAccess.copy_absolute(ProjectSettings.globalize_path(SaveGame.dir.path_join(SaveGame.current + ".save")), points.path_join("q%d_p%d.save" % [quest, uid]))
	if e != OK:
		_say("the save of phase %d is not kept: %s" % [uid, error_string(e)])


func _filters(cb: Dictionary) -> String:
	var out := []
	for f in cb.get("tScriptMessageMap", {}).get("arEventFilters", []):
		for pf in f.get("pMessageFilter", []):
			if pf is Dictionary:
				var e := []
				for k in pf:
					if not (k in ["__type", "dwType", "eParamType"]):
						e.append("%s %s" % [k, String(pf[k].get("name", "")) if pf[k] is Dictionary and pf[k].has("name") else str(pf[k])])
				out.append("%s(%s)" % [String(pf.get("__type", "")).trim_prefix("ScriptEventParam"), ", ".join(e)])
	return "; ".join(out).left(400)


func _picture() -> void:
	if shots == "" or DisplayServer.get_name() == "headless":
		return
	DirAccess.make_dir_recursive_absolute(shots)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg("%s/q%d_p%d.jpg" % [shots, _quest, _uid], 0.8)


# ---- what is said to him ----

func _on_choices(_who: String, labels: Array, convs: Array) -> void:
	if convs.is_empty():
		return
	var i := 0
	for k in labels.size():
		if labels[k] is Dictionary and bool(labels[k].get("quest", false)):
			i = k
			break
	_runner.pick.call_deferred(int(convs[i]))


func _on_killed(_a: Dictionary) -> void:
	_sum.kills += 1
	_still = 0.0


func _on_finished() -> void:
	_done += 1
	_say("QUEST %d done in %d s: %d phases, %.0f m walked, %d kills, %d deaths (life kept up in %d phases), %d times stuck, %d carried, %d stood in for" % [_quest, (Time.get_ticks_msec() - _began) / 1000,
		_sum.phases, _walked, _sum.kills, _sum.deaths, _sum.helps, _sum.stuck, _sum.carried, _sum.stood_in])
	if leave_after > 0 and _done >= leave_after:
		_say("DONE")
		get_tree().quit()
