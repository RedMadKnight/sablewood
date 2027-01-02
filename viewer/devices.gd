extends RefCounted
## The world's devices: chests, shrines, healing wells, waypoints, Lilith's altars, harvest nodes. What makes an actor one,
## whether it can be used now, and what its use does.
##
##   var devices := Devices.new(storage)
##   devices.enter(world)                        the hero is in this world from now on
##   devices.add(Devices.read(st, layouts, world, devices.known()))   read() on the worker, add() on the main thread
##   devices.handles(a) / usable(a) / reach(a) / use(a)   `a`: an actor of ambient.gd, or one of things()
##   devices.things(ambient)                     devices ambient.gd has no actor for (a waypoint has no animation)
##   devices.marks(at)                           what the minimap shows of them
##   devices.tick(delta, game)                   every frame
##
## WHAT IS WHAT. ActorDefinition.ptGizmoData[0].__type names the family, ActorDefinition.eActorGizmoType its number (in all
## actors read, one number has one family; a marker's MarkerActorData.eGizmoType was its actor's in the 1,837 markers compared):
##   ChestGizmoData (1), PvPChestGizmoData (88), QuestChestGizmoData (105), UniqueOperatorChestGizmoData (106),
##   EventRewardChestGizmoData (19)     a chest; eChestGizmoType 1 (herbs, ores): a harvest node
##   ShrineGizmoData (11)               a shrine; with the power Healing_Shrine_Gizmo a healing well
##   WaypointGizmoData (4)              a waypoint
##   HiddenCacheGizmoData (24)          an altar of Lilith
##   PortalGizmoData (2)                a portal: named here, the way itself is world_gates.gd's
## Doors, signs, the stash, traversals, things that break and spawners have code of their own and are none of this file's.
##
## WHEN. BasicGizmoData.tConditionData.snoGizmoCondition and the marker's ptGizmoConditionData[0].snoGizmoCondition hold;
## the lock (LockingGizmoData: the marker's ptLockData[0], else the actor's tLockData) is paid for; it is not used up.
## fGizmoStartsDisabled (the actor's, or the marker's own in ptMarkerBaseGizmoData[0]: 149 chests, among them the dead of Kehjistan's villages that
## lie there as a quest left them) and the marker's fQuestRestricted: only a quest uses it (HYPOTHESIS, by the names).
##
## WHAT IT DOES. The clip AnimKey_Opening, after which it stays open (AnimKey_Open). A shrine casts snoActivationPower, whose
## arBuffs give the name, picture and duration. What a chest holds (snoTreasureClass) and what a well heals is not in
## the client's files: OURS, as in loot.gd. A quest hears of it as event 32: quests' callbacks of that event name chests,
## shrines, altars and switches (also by ScriptEventParamGizmoType); quest_runner.gd posts it.

signal used(a: Dictionary, what: Dictionary)          # use()'s answer
signal gave(a: Dictionary, what: Dictionary)          # a chest's goods reached the hero: {gold, items, lost}
signal refused(a: Dictionary, why: String, text: String)
signal buffs_changed
signal waypoint_found(level_area: int)

const Ranks = preload("res://viewer/ranks.gd")
const Rules = preload("res://viewer/rules.gd")
const HeroEffects = preload("res://viewer/hero_effects.gd")
const Globals = preload("res://viewer/globals.gd")
const Records = preload("res://viewer/records.gd")
const Gates = preload("res://viewer/world_gates.gd")
const Reading = preload("res://viewer/reading.gd")
const Gems = preload("res://viewer/gems.gd")
const GameText = preload("res://viewer/game_text.gd")
const Barriers = preload("res://viewer/barriers.gd")
const GroundLoot = preload("res://viewer/ground_loot.gd")

const FAMILIES := {"ChestGizmoData": "chest", "PvPChestGizmoData": "chest", "QuestChestGizmoData": "chest",
	"UniqueOperatorChestGizmoData": "chest", "EventRewardChestGizmoData": "chest", "ShrineGizmoData": "shrine",
	"WaypointGizmoData": "waypoint", "HiddenCacheGizmoData": "altar", "PortalGizmoData": "portal"}
const NUMBERS := [1, 2, 4, 11, 19, 24, 88, 105, 106]   # their eGizmoType
const GIZMO_WAYPOINT := 4
const CHEST_HARVEST := 1                       # ChestGizmoData.eChestGizmoType: herbs and ores alone have it
const POWER_WELL := "Healing_Shrine_Gizmo"     # 138117
const GROUP_ACTORS := 1
const GROUP_GLOBALS := 21
const GROUP_SETS := 24
const GLOBAL_MARKERS := "global_markers"       # GlobalWaypointData.arGlobalMarkerActors
const LIST_REASONS := "GizmoInoperableReasons"    # string list of hGizmoNotOperableReasonMsgLabel, hGizmoLockLockedMsgLabel
const LIST_USES := "GizmoOperationMessages"       # of hGizmoOperateDescriptionMsgLabel, hGizmoOperateFlavorTextMsgLabel
const GROUP_TEXTS := 42
const EVENT_USED := 32
# ptMsgTriggeredEvents.dwMsgKey (HYPOTHESIS, by what hangs on them): opened or used; no longer usable; usable again
const MSG_USED := 22
const MSG_OFF := 2021
const MSG_ON := 2020
const SAME_PLACE := 0.5      # ours: m within which a marker's place and an actor's are one (as ambient.gd SAVE_AT)
const RELOOK := 0.5          # ours: s between two looks at which places have an actor, and at a condition

# OURS: how rich a chest is, 0 small, 1 a chest (also every class not here), 2 a rich one. The class (snoTreasureClass) is a
# number whose record is not in the client; the actors that share one are of one sort, which is all these say.
const RICHNESS := {1298136: 0, 1298101: 0, 1298075: 0, 1298079: 0, 1298144: 0, 1298156: 0, 1252015: 0, 285170: 0, 1423136: 0, 1423137: 0,   # crates and stones, corpses, weapon and armour racks
	1298977: 2, 2105060: 2, 285173: 2, 1298979: 2, 211296: 2}                                                       # "Chest_Rare", locked ones, the local events' "Heroic"

var storage
# who uses them (the play scene sets these; without one its part of the effect is left out)
var hero = null              # life, life_max, level
var inventory = null         # inventory.gd
var items = null             # items.gd
var runner = null            # quest_runner.gd: keeps the waypoints found
var ambient = null           # ambient.gd: opens the actor's clip
var class_sno := -1
var condition_check: Callable   # a condition's SNO -> whether it holds; unset: storage.condition_holds
var rng := RandomNumberGenerator.new()   # the seeds of what chests give; the draw itself has its own

var world := -1
var places: Array = []       # the markers read: {actor, position, rotation, set, id, shown_if, use_if, lock, restricted, treasure, ...}
var buffs: Array = []        # on the hero now: {power, id, name, text, icon, seconds, left}
var waypoints: Array = []    # level areas whose waypoint is his, when there is no runner to keep them

var _facts := {}             # actor -> facts_of(); {"kind": ""} for one that is no device
var _texts := {}             # string list -> {hash of a label: text}
var _things := {}            # index of a place -> its stand-in
var _used := {}              # world -> [{actor, at, wait}]   wait: s till it can be used again, -1 never
var _held := {}              # condition -> [holds, when asked (ms)]
var _wanted := {}            # actors asked about and not read yet
var _reading := false
var _in_play := false        # tick() is given the game: the worker reads
var _queue: Array = []       # chests whose goods are not drawn yet
var barriers := Barriers.new()     # those of the bosses' fights: read here with the marker sets, scenes.gd ticks them
var _drawing := false
var _look_in := 0.0


func _init(p_storage) -> void:
	storage = p_storage
	rng.randomize()


# ---- reading (pure: on the worker) ----

## What the layouts' marker sets place of the devices and the records of those actors, for add(). `layouts` as area_sound.gd
## read() takes them: scene_layout() or marker_sets_layout() with "chunk" {position, rotation}. `p_world`: its waypoints too.
## `known`: known() of the devices it is for, taken on the main thread before the job; what is in it is not read again.
static func read(st, layouts: Array, p_world := -1, known := {}) -> Dictionary:
	var texts: Dictionary = (known.get("texts", {}) as Dictionary).duplicate()
	var out := {"places": [], "facts": {}, "texts": texts, "barriers": []}
	var sets := {}
	var walls := {}      # actor -> barriers.gd read_actor
	for l in layouts:
		var c: Dictionary = l.get("chunk", {})
		var at := Transform3D(Basis(c.get("rotation", Quaternion.IDENTITY) as Quaternion), c.get("position", Vector3.ZERO) as Vector3)
		for layer in l.get("layers", []):
			_collect(st, int(layer.get("marker_set", -1)), at, [], sets, 0, out.places, {}, func(m, b, xf, conds): _barrier(st, m, b, xf, conds, walls, out.barriers))
	if p_world > 0:
		out.places.append_array(world_waypoints(st, p_world))
	var had: Dictionary = known.get("facts", {})
	for p in out.places:
		if not out.facts.has(p.actor) and not had.has(p.actor):
			out.facts[p.actor] = facts_of(st, p.actor, texts)
		var lock: Dictionary = p.get("lock", {})
		if not lock.is_empty():
			lock["text"] = _by_hash(st, LIST_REASONS, int(lock.label), texts)
	return out


# A marker of an actor group: the barrier of a boss's fight, or anything else. (Only an actor of eActorType 4 is asked for.)
static func _barrier(st, m: Dictionary, b: Dictionary, xf: Transform3D, shown_if: Array, known: Dictionary, out: Array) -> void:
	var actor := _sno(m.snoname)
	if not (int(b.get("eActorType", -1)) in [Barriers.SERVER_PROP, Barriers.GIZMO]):
		return
	# (a door with an own condition or one quests keep shut is theirs: quest_doors.gd)
	var gz := _first(b.get("ptActorGizmoData"))
	if int(b.get("eActorType", -1)) == Barriers.GIZMO and (_sno(_first(gz.get("ptGizmoConditionData")).get("snoGizmoCondition")) > 0 or int(_first(gz.get("ptMarkerBaseGizmoData")).get("fQuestRestricted", 0)) != 0):
		return
	if not known.has(actor):
		known[actor] = Barriers.read_actor(st, actor)
	if (known[actor] as Dictionary).is_empty():
		return
	var conds := shown_if.duplicate()
	_add_condition(conds, _first(b.get("ptServerData")).get("snoPhasingVisibilityCondition"))
	out.append({"actor": actor, "position": xf.origin, "rotation": xf.basis.get_rotation_quaternion(), "scale": xf.basis.get_scale() * _vec(m.get("vecScale"), Vector3.ONE) * float(known[actor].get("size", 1.0)), "shown_if": conds}.merged(known[actor]))


# Whether a marker is one _collect looks at: a prefab, a device, or a thing of an actor group.
static func _ours(m) -> bool:
	if not (m is Dictionary):
		return false
	var b := _first(m.get("ptBase"))
	return String(b.get("__type", "")) == "MarkerPrefabData" or int(b.get("eGizmoType", -1)) in NUMBERS \
		or str(_first(b.get("ptServerData")).get("arActorGroups", [])) != "[]"


static func _collect(st, set_sno: int, at: Transform3D, shown_if: Array, sets: Dictionary, depth: int, out: Array, custom := {}, grouped := Callable()) -> void:
	if set_sno <= 0:
		return
	if not sets.has(set_sno):
		var rec := Records.of(st, set_sno)
		sets[set_sno] = rec if (rec.get("tMarkerSet", []) as Array).any(_ours) else null      # (most sets hold none of it and are not kept)
	var stands = Gates.changed_record(st, set_sno, sets[set_sno], custom)
	if stands == null:
		return
	var ms: Dictionary = stands
	var conds := shown_if.duplicate()
	_add_condition(conds, ms.get("snoCampaignEnableCondition"))
	for m in ms.get("tMarkerSet", []):
		if not (m is Dictionary) or not (m.get("snoname") is Dictionary):
			continue
		var b := _first(m.get("ptBase"))
		var sno := _sno(m.snoname)
		var group := int(m.snoname.get("group", -1))
		var number := int(b.get("eGizmoType", -1))
		var kind := String(b.get("__type", ""))
		if grouped.is_valid() and sno > 0 and kind == "MarkerActorData" and group == GROUP_ACTORS and str(_first(b.get("ptServerData")).get("arActorGroups", [])) != "[]":
			grouped.call(m, b, at * _transform(m.get("transform")), conds)
		if sno <= 0 or not ((kind == "MarkerPrefabData" and group == GROUP_SETS) or (kind == "MarkerActorData" and group == GROUP_ACTORS and number in NUMBERS)):
			continue
		var xf := at * _transform(m.get("transform"))
		if group == GROUP_SETS:
			if depth < Rules.whole("world.prefab_depth", 4):
				_collect(st, sno, xf * Transform3D(Basis.from_scale(_vec(m.get("vecScale"), Vector3.ONE)), Vector3.ZERO), conds, sets, depth + 1, out, Gates.customized(b, custom), grouped)
			continue
		if number == GIZMO_WAYPOINT:
			continue      # the global list has them all, with the level area that names each (world_waypoints)
		var gz := _first(b.get("ptActorGizmoData"))
		var mine := conds.duplicate()
		_add_condition(mine, _first(b.get("ptServerData")).get("snoPhasingVisibilityCondition"))
		var p := {"actor": sno, "position": xf.origin, "rotation": xf.basis.get_rotation_quaternion(), "set": set_sno,
			"id": int(m.get("nID", -1)), "shown_if": mine, "use_if": _sno(_first(gz.get("ptGizmoConditionData")).get("snoGizmoCondition")),
			"restricted": ["fQuestRestricted", "fGizmoStartsDisabled"].any(func(k): return int(_first(gz.get("ptMarkerBaseGizmoData")).get(k, 0)) != 0)}
		var lock := _first(gz.get("ptLockData"))
		if not lock.is_empty():
			p["lock"] = lock_of(lock)
		var chest := _first(gz.get("ptChestGizmoData"))
		if int(chest.get("fOverrideActorTreasureClass", 0)) != 0:
			p["treasure"] = _sno(chest.get("snoTreasureClass"))
		out.append(p)


## The waypoints of a world: GlobalMarkerActor {snoActor, eGizmoType, snoWorld, tWorldTransform, snoLevelArea,
## snoCampaignEnableCondition}. A waypoint is named by its level area (GoToWaypointMessage.snoLevelArea).
static func world_waypoints(st, p_world: int) -> Array:
	var out := []
	var rec = JSON.parse_string(st.record_json(_named(st, GROUP_GLOBALS, GLOBAL_MARKERS)))
	if not (rec is Dictionary):
		return out
	for m in _first(rec.get("ptContent")).get("arGlobalMarkerActors", []):
		if not (m is Dictionary) or int(m.get("eGizmoType", -1)) != GIZMO_WAYPOINT or _sno(m.get("snoWorld")) != p_world:
			continue
		var xf := _transform(m.get("tWorldTransform"))
		var shown := []
		_add_condition(shown, m.get("snoCampaignEnableCondition"))
		out.append({"actor": _sno(m.get("snoActor")), "position": xf.origin, "rotation": xf.basis.get_rotation_quaternion(),
			"set": _sno(m.get("snoMarkerSet")), "id": -1, "shown_if": shown, "use_if": -1, "restricted": false, "level_area": _sno(m.get("snoLevelArea"))})
	return out


## What an actor's record says of it as a device; {"kind": ""} for any other actor.
static func facts_of(st, actor: int, texts := {}) -> Dictionary:
	var text: String = st.record_json(actor) if actor > 0 else ""
	if not text.contains("GizmoData\""):
		return {"kind": ""}
	var rec = JSON.parse_string(text)
	var g := _first(rec.get("ptGizmoData")) if rec is Dictionary else {}
	var kind := String(FAMILIES.get(String(g.get("__type", "")), ""))
	var f := {"kind": kind, "number": int(rec.get("eActorGizmoType", -1)) if rec is Dictionary else -1}
	# flGizmoUseTime: how long he holds his hand to it (0.1 to 6 s, on 781 actors). All but nine of them have fGizmoShowProgressBar, and nearly all a
	# word for it, hGizmoChannelingLabel ("Unlocking...", "Retrieving..."): of switches, a quest's chests, shrines, doors.
	f["use_time"] = float(g.get("flGizmoUseTime", 0.0))
	f["use_bar"] = int(g.get("fGizmoShowProgressBar", 0)) != 0
	f["using"] = _by_hash(st, LIST_USES, int(g.get("hGizmoChannelingLabel", 0)), texts)
	f["own_reach"] = float(g.get("flOperationRadius", 0.0))
	if kind == "":
		return f
	# flOperationRadius is counted from the body's edge: Healing_Well_Basic has 0.4 with a body of 0.5 (wcylBounds.wdRadius)
	# no one stands within. None is used from nearer than GlobalData.flGizmoMinOperationRadius, 1 m (most chests have 0).
	f["reach"] = float(_dict(rec.get("wcylBounds")).get("wdRadius", 0.0)) + maxf(float(g.get("flOperationRadius", 0.0)), Globals.num(st, "flGizmoMinOperationRadius", 1.0))
	f["use_if"] = _sno(_dict(g.get("tConditionData")).get("snoGizmoCondition"))
	f["disabled"] = int(g.get("fGizmoStartsDisabled", 0)) != 0
	# HYPOTHESIS: nCooldown in seconds (1 to 30 on 18 of them)
	f["cooldown"] = float(g.get("nCooldown", 0.0))
	f["again"] = int(g.get("bImmediatelyReusable", 0)) != 0
	f["click_effect"] = _sno(g.get("snoOnClickEffect"))
	f["refusal"] = _by_hash(st, LIST_REASONS, int(g.get("hGizmoNotOperableReasonMsgLabel", 0)), texts)
	f["about"] = _by_hash(st, LIST_USES, int(g.get("hGizmoOperateDescriptionMsgLabel", 0)), texts)
	f["flavor"] = _by_hash(st, LIST_USES, int(g.get("hGizmoOperateFlavorTextMsgLabel", 0)), texts)
	f["lock"] = lock_of(_dict(g.get("tLockData")))
	if not (f.lock as Dictionary).is_empty():
		f.lock["text"] = _by_hash(st, LIST_REASONS, int(f.lock.label), texts)
	if kind == "chest":
		f["treasure"] = _sno(g.get("snoTreasureClass"))
		f["solid_after"] = int(g.get("fChestRemovesCollisionOnOperation", 0)) == 0
		f["by_nearness"] = int(g.get("fChestOperatesOnProximity", 0)) != 0
		if int(g.get("eChestGizmoType", 0)) == CHEST_HARVEST:
			f.kind = "harvest"
	elif kind == "shrine":
		var power := _sno(g.get("snoActivationPower"))
		f["power"] = power
		if power > 0 and String(st.sno_info(power).get("name", "")) == POWER_WELL:
			f.kind = "well"
		else:
			f["buff"] = buff_of(st, power)
	# ptUIData[0]: the minimap's picture before and after the use. No field gives one over the thing itself: the sign floating
	# over a shrine is an effect group of its message 1000.
	var ui := _first(rec.get("ptUIData"))
	f["icon"] = int(ui.get("hMinimapIcon", 0))
	f["icon_used"] = int(ui.get("hMinimapIconGizmoUsed", 0))
	f["icon_shown"] = int(ui.get("fMinimapActiveByDefault", 0)) != 0 or int(g.get("fForceMinimapIcon", 0)) != 0
	f["under_fog"] = int(ui.get("fMinimapRespectsFoW", 0)) != 0 or int(ui.get("fMinimapRespectsRevealRadius", 0)) != 0      # not shown where he has not been
	f["icon_far"] = float(ui.get("flMinimapMaxVisRange", 0.0))       # 60 on shrines and wells; 0: no limit
	f["icon_if"] = _sno(_dict(ui.get("unk_c6ec070")).get("snoCondition"))   # ..._MinimapVisibility_Condition
	var anims: Dictionary = st.actor_animations(actor).get("animations", {})
	f["anim_use"] = int(anims.get("AnimKey_Opening", -1))
	f["anim_after"] = int(anims.get("AnimKey_Open", -1))
	return f


## A LockingGizmoData: {item, count, consumed, currency, amount, label}; {} when it asks for nothing.
static func lock_of(d: Dictionary) -> Dictionary:
	var item := _sno(d.get("snoGizmoLockItemRequiredToOperate"))
	var currency := int(d.get("eCurrencyType", -1))
	var amount := int(d.get("dwCurrencyAmount", 0))
	if item <= 0 and (currency < 0 or amount <= 0):
		return {}      # (nGizmoLockItemCountRequiredToOperate is 1 on those without a lock too)
	return {"item": item, "count": maxi(1, int(d.get("nGizmoLockItemCountRequiredToOperate", 1))) if item > 0 else 0,
		"consumed": int(d.get("fGizmoLockItemConsumedOnOperation", 0)) != 0, "currency": currency if amount > 0 else -1, "amount": amount,
		"label": int(d.get("hGizmoLockLockedMsgLabel", 0)), "text": ""}


## The buff a shrine's power leaves: the first of PowerDefinition.arBuffs the player sees (bVisibleInUI); {} when it has none
## (138 shrines cast Test_DoNothing). What it does to the hero's numbers is in no field read.
static func buff_of(st, power: int) -> Dictionary:
	if power <= 0:
		return {}
	var rec = JSON.parse_string(st.record_json(power))
	if not (rec is Dictionary):
		return {}
	var forms := []
	for x in rec.get("ptScriptFormulas", []):
		forms.append(String(_dict(_dict(x).get("tFormula")).get("formula", "")))
	for b in rec.get("arBuffs", []):
		if not (b is Dictionary) or int(b.get("bVisibleInUI", 0)) == 0:
			continue
		var id := int(b.get("dwBuffId", 0))
		return {"power": power, "id": id, "name": GameText.plain(String(st.text(power, "Buff%d_Name" % id))),
			"text": GameText.plain(String(st.text(power, "Buff%d_Description" % id))), "icon": int(b.get("hIcon", 0)),
			"seconds": seconds(String(_dict(b.get("tDuration")).get("formula", "")), forms)}
	return {}


## A duration's formula ("SF_4", and that "30*(1+Shrine_Elixir_Duration_Bonus)"): SF_n is the power's n-th script formula, any
## other name an attribute the hero has nothing of (0). 0 when it is no such formula.
static func seconds(formula: String, forms: Array, depth := 0) -> float:
	if formula.strip_edges() == "" or depth > 4:
		return 0.0
	var out := ""
	var at := 0
	for m in RegEx.create_from_string("[A-Za-z_][A-Za-z_0-9.#]*|[0-9]*\\.?[0-9]+").search_all(formula):
		out += formula.substr(at, m.get_start() - at)
		at = m.get_end()
		var w := m.get_string()
		if w.to_upper().begins_with("SF_") and w.substr(3).is_valid_int():
			var n := int(w.substr(3))
			out += "(%f)" % (seconds(forms[n], forms, depth + 1) if n < forms.size() else 0.0)
		elif w.is_valid_float():
			out += "%f" % float(w)       # (whole numbers would be divided as such)
		elif formula.substr(at).strip_edges(true, false).begins_with("("):
			out += w.to_lower()          # a function: Min, Max
		else:
			out += "0.0"
	out += formula.substr(at)
	var e := Expression.new()
	if e.parse(out) != OK:
		return 0.0
	var v = e.execute([], null, false)
	return float(v) if not e.has_execute_failed() and (v is float or v is int) else 0.0


# The text of a string list whose label has this hash. `texts` keeps the lists read: name -> {hash: text}.
static func _by_hash(st, list: String, h: int, texts: Dictionary) -> String:
	if h == 0:
		return ""
	if not texts.has(list):
		var by := {}
		var all: Dictionary = st.texts(_named(st, GROUP_TEXTS, list))
		for label in all:
			by[GameText.token_hash(String(label))] = String(all[label])
		texts[list] = by
	return GameText.plain(String(texts[list].get(h & 0xFFFFFFFF, "")))


static func _named(st, group: int, name: String) -> int:
	for e in st.toc_entries(group):
		if String(e.name) == name:
			return int(e.id)
	return -1


static func _first(v) -> Dictionary:
	return v[0] if v is Array and not (v as Array).is_empty() and v[0] is Dictionary else {}


static func _dict(v) -> Dictionary:
	return v if v is Dictionary else {}


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else (int(v) if v is float or v is int else -1)


static func _vec(v, other := Vector3.ZERO) -> Vector3:
	return Vector3(float(v[0]), float(v[1]), float(v[2])) if v is Array and (v as Array).size() >= 3 else other


static func _transform(v) -> Transform3D:
	var t := _dict(v)
	var q := _dict(t.get("q"))
	var r := Quaternion(float(q.get("x", 0.0)), float(q.get("y", 0.0)), float(q.get("z", 0.0)), float(q.get("w", 1.0)))
	return Transform3D(Basis(r.normalized() if r.length_squared() > 0.0 else Quaternion.IDENTITY), _vec(t.get("wp")))


static func _add_condition(to: Array, v) -> void:
	var c := _sno(v)
	if c > 0 and not (c in to):
		to.append(c)


# ---- the world in play ----

## The hero is in another world: its places are read anew, what was used there stays used.
func enter(p_world: int) -> void:
	world = p_world
	places = []
	for t in _things.values():
		if is_instance_valid(t.node):
			(t.node as Node).queue_free()
	_things = {}
	_look_in = 0.0


## A world begun anew (a dungeon's tiles laid again, not those of a save): what was used in it can be used again.
func forget(p_world: int) -> void:
	_used.erase(p_world)


## What read() gave. A place read twice (a chunk that came back) is one.
func add(r: Dictionary) -> void:
	barriers.add(r.get("barriers", []))
	_facts.merge(r.get("facts", {}))
	_texts.merge(r.get("texts", {}))
	for p in r.get("places", []):
		if not places.any(func(o): return o.actor == p.actor and (o.position as Vector3).distance_to(p.position) <= SAME_PLACE):
			places.append(p)
	_look_in = 0.0


## For read(): the actors and string lists read so far.
func known() -> Dictionary:
	return {"facts": _facts.duplicate(), "texts": _texts.duplicate()}


## What is known of an actor (facts_of). In play one that no marker set read has placed is read by the worker (tick) and is no
## device until then: a click asks for every actor about.
func facts(actor: int) -> Dictionary:
	if not _facts.has(actor):
		if _in_play or storage == null or not Reading.may():
			_wanted[actor] = true
			return {"kind": "", "unread": true}
		_facts[actor] = facts_of(storage, actor, _texts)
	return _facts[actor]


# A part of those asked for, per job of the worker.
func _read_next(game) -> void:
	if _reading or _wanted.is_empty() or not game.worker_free():
		return
	var some: Array = _wanted.keys().slice(0, Rules.whole("devices.reads_per_job", 40))
	var st = storage
	var texts := _texts.duplicate()
	var work := func():
		var out := {}
		for actor in some:
			out[actor] = facts_of(st, actor, texts)
		return out
	_reading = game.run(work, func(r):
		_reading = false
		_facts.merge(r)
		_texts.merge(texts)
		for actor in some:
			_wanted.erase(actor))


## "chest", "harvest", "shrine", "well", "waypoint", "altar", "portal"; "" for any other actor.
func kind_of(a: Dictionary) -> String:
	return String(facts(int(a.get("actor", -1))).kind)


## Whether its use is this file's (a portal is walked into: world_gates.gd).
func handles(a: Dictionary) -> bool:
	return not (kind_of(a) in ["", "portal"])


## How near he uses it, centre to centre.
func reach(a: Dictionary) -> float:
	return float(facts(int(a.get("actor", -1))).get("reach", 1.0))


## What using any thing takes: {seconds, text, bar}; no seconds when it is done at once.
func takes(a: Dictionary) -> Dictionary:
	var f := facts(int(a.get("actor", -1)))
	return {"seconds": float(f.get("use_time", 0.0)) * Rules.num("play.use_time_times", 1.0), "text": String(f.get("using", "")), "bar": bool(f.get("use_bar", false))}


## The marker it stands by; {} when its set was not read.
func place_of(a: Dictionary) -> Dictionary:
	if a.get("place_of") is Dictionary:
		return a.place_of
	var at := _at(a)
	for p in places:
		if int(p.actor) == int(a.get("actor", -1)) and (p.position as Vector3).distance_to(at) <= SAME_PLACE:
			a["place_of"] = p
			return p
	return {}


func _at(a: Dictionary) -> Vector3:
	return a.home if a.get("home") is Vector3 else (a.node as Node3D).position


## Why it cannot be used now: "" (it can), "hidden", "used", "quest" (only a quest uses it), "condition", "locked".
func why_not(a: Dictionary) -> String:
	var f := facts(int(a.get("actor", -1)))
	var p := place_of(a)
	if not is_instance_valid(a.get("node")) or not (a.node as Node3D).visible or not _shown(p):
		return "hidden"
	if is_used(a):
		return "used"
	if bool(f.get("disabled", false)) or bool(p.get("restricted", false)):
		return "quest"
	if not holds(int(f.get("use_if", -1))) or not holds(int(p.get("use_if", -1))):
		return "condition"
	return "" if _can_pay(lock_at(a)) else "locked"


## Whether the hand is shown over it: also over a locked one, which says why when it is tried.
func usable(a: Dictionary) -> bool:
	return handles(a) and why_not(a) in ["", "locked"]


func is_used(a: Dictionary) -> bool:
	var f := facts(int(a.get("actor", -1)))
	if String(f.kind) == "waypoint":
		return false         # one that is his takes him further (the map of waypoints)
	return not _used_entry(int(a.get("actor", -1)), _at(a)).is_empty() or (bool(a.get("opened", false)) and not bool(f.get("again", false)))


func lock_at(a: Dictionary) -> Dictionary:
	var p := place_of(a)
	return p.lock if p.has("lock") else facts(int(a.get("actor", -1))).get("lock", {})


func holds(condition: int) -> bool:
	if condition <= 0:
		return true
	if condition_check.is_valid():
		return bool(condition_check.call(condition))
	var now := Time.get_ticks_msec()
	var known = _held.get(condition)
	if known == null or now - int(known[1]) >= RELOOK * 1000.0:
		if storage == null or not Reading.may():
			return known != null and bool(known[0])
		known = [bool(storage.condition_holds(condition)), now]
		_held[condition] = known
	return bool(known[0])


func _shown(p: Dictionary) -> bool:
	return (p.get("shown_if", []) as Array).all(func(c): return holds(int(c)))


func _can_pay(l: Dictionary) -> bool:
	if l.is_empty():
		return true
	if inventory == null:
		return false
	return (int(l.item) <= 0 or _held_items(int(l.item)) >= int(l.count)) \
		and (int(l.currency) < 0 or int(inventory.currencies.get(int(l.currency), 0)) >= int(l.amount))


func _held_items(sno: int) -> int:
	var n := 0
	for tab in inventory.TABS:
		for c in inventory.cells(tab):
			if int((c as Dictionary).get("sno", -1)) == sno:
				n += maxi(1, int(c.get("count", 1)))
	return n


func _pay(l: Dictionary) -> void:
	if l.is_empty():
		return
	if int(l.currency) >= 0:
		inventory.spend(int(l.currency), int(l.amount))
	if int(l.item) > 0 and bool(l.consumed):
		var left := int(l.count)
		for tab in inventory.TABS:
			for i in (inventory.cells(tab) as Array).size():
				if left > 0 and int((inventory.cells(tab)[i] as Dictionary).get("sno", -1)) == int(l.item):
					left -= int(inventory.remove(tab, i, left).get("count", 1))


## Which use would be made of it, nothing done: {kind, actor, at, event, message, anim, after, stays, effect...}.
func plan(a: Dictionary) -> Dictionary:
	var f := facts(int(a.get("actor", -1)))
	var p := place_of(a)
	var out := {"kind": f.kind, "actor": int(a.get("actor", -1)), "at": _at(a), "event": EVENT_USED, "gizmo": int(f.get("number", -1)),
		"marker": "%d:%d" % [int(p.set), int(p.id)] if int(p.get("id", -1)) >= 0 else "", "message": MSG_USED,
		"anim": int(f.get("anim_use", -1)), "after": int(f.get("anim_after", -1)), "click_effect": int(f.get("click_effect", -1)),
		"stays_used": not bool(f.get("again", false)) and f.kind != "waypoint", "again_in": float(f.get("cooldown", 0.0))}
	match String(f.kind):
		"chest":
			out["treasure"] = int(p.get("treasure", f.get("treasure", -1)))
			out["rank"] = int(RICHNESS.get(out.treasure, 1)) if int(out.treasure) > 0 else -1   # no class: it holds nothing (a quest's)
		"harvest":
			out["treasure"] = int(p.get("treasure", f.get("treasure", -1)))    # its herbs and ores are not given yet
		"shrine":
			out["power"] = int(f.get("power", -1))
			out["buff"] = f.get("buff", {})
		"well":
			out["power"] = int(f.get("power", -1))
			out["heals"] = Rules.num("devices.well_heal", 1.0)      # OURS: this part of the whole life (the power's record gives no amount)
		"waypoint":
			out["level_area"] = int(p.get("level_area", -1))
	return out


## The hero uses it. The answer is plan()'s, {} when it cannot be used (`refused` says why).
func use(a: Dictionary) -> Dictionary:
	if not handles(a):
		return {}
	var why := why_not(a)
	if why != "":
		var l := lock_at(a)
		var said := String(l.get("text", "")) if why == "locked" else ""
		refused.emit(a, why, said if said != "" else String(facts(int(a.actor)).get("refusal", "")))
		return {}
	_pay(lock_at(a))
	var what := plan(a)
	_open(a, false)
	if bool(what.stays_used):
		_used_list().append({"actor": int(a.actor), "at": _at(a), "wait": float(what.again_in) if float(what.again_in) > 0.0 else -1.0})
	match String(what.kind):
		"chest":
			if int(what.rank) >= 0:
				_queue.append({"a": a, "rank": int(what.rank), "level": _level(), "seed": rng.randi()})
		"shrine":
			_take_buff(what.buff)
		"well":
			if hero != null and "life_max" in hero and float(hero.life) > 0.0:
				HeroEffects.heal(inventory.fight if inventory != null else null, hero, float(hero.life_max) * float(what.heals))
		"waypoint":
			what["new"] = _activate(int(what.level_area))
	print("devices: %s %d at %s is used" % [what.kind, int(a.actor), (what.at as Vector3).snapped(Vector3.ONE * 0.1)])
	used.emit(a, what)
	return what


# The clip of its opening (`whole`: it stands open already, from a save). Whether one walks through it then is the record's.
func _open(a: Dictionary, whole: bool) -> void:
	if ambient == null or a.get("player") == null or bool(a.get("opened", false)):
		return
	var body := float(a.radius)
	a["solid_after"] = bool(facts(int(a.actor)).get("solid_after", true))
	a["again"] = bool(facts(int(a.actor)).get("again", false))
	if not ambient._open(a):
		return
	if a.solid_after:
		a.radius = body
	if a.again:
		a.opened = false          # used as often as he likes: the clip plays each time
	if whole:
		ambient.open_already(a)


func _level() -> int:
	return maxi(1, int(hero.level)) if hero != null and "level" in hero else 1


# ---- waypoints ----

func knows_waypoint(level_area: int) -> bool:
	if runner != null and is_instance_valid(runner):
		return ((runner.book as Dictionary).get("found", {}) as Dictionary).get("waypoints", []).any(func(w): return int(w) == level_area)
	return level_area in waypoints


func _activate(level_area: int) -> bool:
	if level_area <= 0 or knows_waypoint(level_area):
		return false
	if runner != null and is_instance_valid(runner):
		runner.activate_waypoint(level_area)
	else:
		waypoints.append(level_area)
	waypoint_found.emit(level_area)
	return true


# ---- buffs ----

# The same buff again begins anew (OURS).
func _take_buff(b: Dictionary) -> void:
	if b.is_empty() or float(b.seconds) <= 0.0:
		return
	buffs = buffs.filter(func(o): return int(o.power) != int(b.power))
	var mine := b.duplicate()
	mine["left"] = float(b.seconds)
	buffs.append(mine)
	buffs_changed.emit()


# ---- what a chest gives: OURS throughout ----

## The goods of a chest: {gold, items}. Its draws come from its own seed, so it may run on the worker.
static func goods(p_items, rank: int, level: int, p_class: int, seed: int) -> Dictionary:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	var out := {"gold": 0, "items": []}
	if r.randf() < Rules.num("devices.gold_chance_%d" % rank, [0.6, 1.0, 1.0][rank]):
		out.gold = roundi(r.randi_range(Rules.whole("loot.gold_least", 2), Rules.whole("loot.gold_most", 6)) * level * Rules.num("devices.gold_times_%d" % rank, [1.0, 3.0, 8.0][rank]))
	# so many things on the average: 1.5 is one, and another half of the times
	var many := Rules.num("devices.items_%d" % rank, [0.15, 1.5, 3.0][rank])
	var n := int(many) + (1 if r.randf() < many - int(many) else 0)
	for i in n if p_items != null else 0:
		var thing: Dictionary = p_items.drop(level, {"rarity": [Ranks.PLAIN, Ranks.CHAMPION, Ranks.ELITE][rank]}, p_class, int(r.randi() & 0x7fffffff))
		if not thing.is_empty():
			Gems.give_sockets(p_items, thing, r)
			out.items.append(thing)
	if rank > 0 and p_items != null:
		var gem: Dictionary = Gems.draw(p_items, level, r)
		if not gem.is_empty():
			out.items.append(gem)
	return out


func _give(a: Dictionary, g: Dictionary) -> void:
	var got := []
	var lost := []
	if inventory != null:
		if int(g.gold) > 0:
			inventory.add_currency(inventory.CURRENCY_GOLD, int(g.gold))
		for thing in g.items:
			(got if int(inventory.add(thing)) == 0 else lost).append(thing)      # (as loot.gd: what finds no room is lost)
	print("devices: chest %d gives %d gold and %s%s" % [int(a.get("actor", -1)), int(g.gold), str(got.map(func(t): return String(t.get("name", "?")))),
		", no room for %d" % lost.size() if not lost.is_empty() else ""])
	gave.emit(a, {"gold": int(g.gold), "items": got, "lost": lost})


## Draws and hands over what waits, here and now: before the last save, and in a check with no worker (`game`: game.gd, whose
## job is waited for first).
func settle(game = null) -> void:
	if _queue.is_empty():
		return
	if game != null:
		game.wait_worker()
	var all := _queue
	_queue = []
	for q in all:
		_give(q.a, goods(items, int(q.rank), int(q.level), class_sno, int(q.seed)))


# The worker draws them once the list of all items is read (items.gd index_ready).
func _draw_next(game) -> void:
	if _drawing or _queue.is_empty() or (items != null and not items.index_ready()) or game.busy:
		return
	var all := _queue
	var its = items
	var cls := class_sno
	var work := func(): return all.map(func(q): return goods(its, int(q.rank), int(q.level), cls, int(q.seed)))
	_drawing = game.run(work, func(r):
		_drawing = false
		if not is_same(all, _queue):
			return                  # settle() gave them meanwhile
		_queue = all.slice(r.size())
		for i in r.size():
			var node = all[i].a.get("node")
			_give(all[i].a, GroundLoot.leave(r[i], int(all[i].a.get("actor", -1)), (node as Node3D).position) if is_instance_valid(node) else r[i]))


# ---- every frame ----

func tick(delta: float, game = null) -> void:
	if not buffs.is_empty():
		for b in buffs:
			b.left -= delta
		var n := buffs.size()
		buffs = buffs.filter(func(b): return float(b.left) > 0.0)
		if buffs.size() != n:
			buffs_changed.emit()
	var gone := false
	for u in _used_list():
		if float(u.wait) > 0.0:
			u.wait = maxf(0.0, float(u.wait) - delta)
			gone = gone or float(u.wait) == 0.0
	if gone:
		for u in _used_list():
			if float(u.wait) == 0.0:
				_close(int(u.actor), u.at)
		_used[world] = _used_list().filter(func(u): return float(u.wait) != 0.0)
	if game != null:
		_in_play = true
		_draw_next(game)
		_read_next(game)


# It can be used again: it stands closed (OURS: at once, AnimKey_Closing is not read by ambient.gd).
func _close(actor: int, at: Vector3) -> void:
	if ambient == null:
		return
	for a in ambient.actors:
		if int(a.get("actor", -1)) == actor and a.get("opened", false) and _at(a).distance_to(at) <= SAME_PLACE and is_instance_valid(a.node):
			a.opened = false
			var player = a.get("player")
			if player != null and player.has_animation("idle"):
				player.play("idle")


## The devices the scene has no actor of ambient.gd for, as such actors {node, player, radius, actor, place_of...}: a waypoint, a
## chest without a clip. Their nodes are put under `p_ambient`. Those used in an earlier game are opened here, too.
func things(p_ambient) -> Array:
	var now := Time.get_ticks_msec() / 1000.0
	if now >= _look_in:
		_look_in = now + RELOOK
		_match(p_ambient)
	return _things.values()


func _match(p_ambient) -> void:
	var by := {}         # actor -> its entries of ambient.gd
	for a in p_ambient.actors:
		if is_instance_valid(a.get("node")):
			var k := int(a.get("actor", -1))
			if not by.has(k):
				by[k] = []
			by[k].append(a)
	for i in places.size():
		var p: Dictionary = places[i]
		var own := {}
		for a in by.get(int(p.actor), []):
			if _at(a).distance_to(p.position) <= SAME_PLACE:
				own = a
				break
		if not own.is_empty():
			if not own.get("opened", false) and not _used_entry(int(p.actor), p.position).is_empty():
				_open(own, true)
			if _things.has(i):
				(_things[i].node as Node).queue_free()
				_things.erase(i)
		elif not _things.has(i) and not (String(facts(int(p.actor)).kind) in ["", "portal"]):
			var n := Node3D.new()
			n.name = "Device"
			p_ambient.add_child(n)
			n.position = p.position
			_things[i] = {"node": n, "player": null, "radius": 0.0, "actor": int(p.actor), "home": p.position, "place_of": p, "walk": false, "held": false}


## What the minimap shows of them around `at`: [{position, icon (a picture's handle), used, actor, kind}]. The caller leaves out
## what lies under the fog (fMinimapRespectsFoW is 1 on shrines and wells).
func marks(at: Vector3) -> Array:
	var out := []
	for p in places:
		var f := facts(int(p.actor))
		if f.kind in ["", "portal"] or int(f.get("icon", 0)) == 0 and int(f.get("icon_used", 0)) == 0:
			continue
		var d := Vector2(p.position.x - at.x, p.position.y - at.y).length()
		if float(f.icon_far) > 0.0 and d > float(f.icon_far) or not (bool(f.icon_shown) or f.kind == "waypoint"):   # (OURS: every waypoint)
			continue
		# HYPOTHESIS: a waypoint's "used" picture is that of one the hero has
		var is_done: bool = knows_waypoint(int(p.get("level_area", -1))) if f.kind == "waypoint" else not _used_entry(int(p.actor), p.position).is_empty()
		var icon := int(f.icon_used if is_done else f.icon)
		if icon != 0 and holds(int(f.icon_if)) and _shown(p):
			out.append({"position": p.position, "icon": icon, "used": is_done, "actor": int(p.actor), "kind": f.kind, "under_fog": bool(f.get("under_fog", true))})
	return out


## Whether the thing of this actor at this place of world `of` was used.
func was_used(of: int, actor: int, at: Vector3) -> bool:
	return (_used.get(of, []) as Array).any(func(u): return int(u.actor) == actor and (u.at as Vector3).distance_to(at) <= SAME_PLACE)


# ---- the save ----

func _used_list() -> Array:
	if not _used.has(world):
		_used[world] = []
	return _used[world]


func _used_entry(actor: int, at: Vector3) -> Dictionary:
	for u in _used_list():
		if int(u.actor) == actor and (u.at as Vector3).distance_to(at) <= SAME_PLACE:
			return u
	return {}


func to_save() -> Dictionary:
	var w := {}
	for k in _used:
		if not (_used[k] as Array).is_empty():
			w[str(k)] = _used[k].map(func(u): return [u.actor, u.at.x, u.at.y, u.at.z, u.wait])
	return {"used": w, "waypoints": waypoints.duplicate(), "buffs": buffs.duplicate(true)}


func from_save(d: Dictionary) -> void:
	_used = {}
	var w = d.get("used")
	for k in w if w is Dictionary else {}:
		_used[int(k)] = []
		for u in w[k] if w[k] is Array else []:
			if u is Array and u.size() >= 5:
				_used[int(k)].append({"actor": int(u[0]), "at": Vector3(u[1], u[2], u[3]), "wait": float(u[4])})
	waypoints = []
	for a in d.get("waypoints", []) if d.get("waypoints") is Array else []:
		waypoints.append(int(a))
	buffs = []
	for b in d.get("buffs", []) if d.get("buffs") is Array else []:
		if b is Dictionary and b.has("left"):
			var mine: Dictionary = b.duplicate()
			for k in ["power", "id", "icon"]:       # (JSON gives them back as floats)
				mine[k] = int(b.get(k, 0))
			buffs.append(mine)
	_look_in = 0.0
	buffs_changed.emit()
