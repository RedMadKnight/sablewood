extends Node
# Doors kept for a quest (docs/11 QD4k): a door's marker with fQuestRestricted 1 and a condition of its own
# (ptGizmoConditionData.snoGizmoCondition): the gate of Elias' chamber, 947750:961, whose condition holds in no phase of
# 574680 before 313, once the noble has told the hero to go in. While the condition does not hold nobody opens it.
# HYPOTHESIS, OURS: as it begins to hold the door opens by itself (the game's server does it; no record says who).
# One that starts disabled (fGizmoStartsDisabled) and has no condition, nobody opens: the grating of the shrine in Clocheen,
# 752705:51, that Arlo and Maisie hide behind. HYPOTHESIS, OURS: it opens in the phase that waits for a talk with a person of
# the same set who stands within `world.quest_door_person` metres of it (535877, phase 150: Arlo, 752705:49, 2.0 m).

const Steps = preload("res://viewer/frame_steps.gd")
const Reading = preload("res://viewer/reading.gd")

const EVENT_TALKED := 11

var play = null           # the prologue
var _sets := {}           # marker set -> [[marker key, condition]] of its doors, null while it is read
var _wait := 0.0
var _held := {}           # marker key -> the condition held when last looked


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


static func _first(v) -> Dictionary:
	return v[0] if v is Array and not v.is_empty() and v[0] is Dictionary else {}


## [[marker key, condition]] of the doors a set keeps for a quest; condition 0: one that starts disabled and has none.
static func doors_of(record, set_id: int) -> Array:
	var out := []
	for m in (record.get("tMarkerSet", []) if record is Dictionary else []):
		var b := _first(m.get("ptBase")) if m is Dictionary else {}
		if b.is_empty() or int(b.get("eGizmoType", -1)) != 0 or int(b.get("eActorType", -1)) != 2:
			continue
		var g := _first(b.get("ptActorGizmoData"))
		var cond := _sno(_first(g.get("ptGizmoConditionData")).get("snoGizmoCondition"))
		if cond > 0 and int(_first(g.get("ptMarkerBaseGizmoData")).get("fQuestRestricted", 0)) != 0:
			out.append(["%d:%d" % [set_id, int(m.get("nID", -1))], cond])
		elif cond <= 0 and int(_first(g.get("ptMarkerBaseGizmoData")).get("fGizmoStartsDisabled", 0)) != 0 and not g.get("ptDoorGizmoData", []).is_empty():
			out.append(["%d:%d" % [set_id, int(m.get("nID", -1))], 0])
	return out


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_work(dt)
	Steps.part("the quest's doors", t0)


func _work(dt: float) -> void:
	_wait -= dt
	if _wait > 0.0:
		return
	_wait = 0.5
	var view = play.view if play != null and is_instance_valid(play) else null
	var r = play.runner if view != null and is_instance_valid(view) else null
	if r == null or not is_instance_valid(r) or view.ambient == null or not is_instance_valid(view.ambient) or play._changing:
		return
	var unread := {}
	for k in r.markers:
		var s := int(String(k).get_slice(":", 0))
		if s > 0 and not _sets.has(s):
			unread[s] = true
	if not unread.is_empty():
		var ids := unread.keys()
		var st = Game.storage
		if Game.run(func():
				var got := {}
				for s in ids:
					var text: String = st.record_json(s)
					got[s] = doors_of(JSON.parse_string(text), s) if ["fQuestRestricted", "fGizmoStartsDisabled"].any(func(f): return text.contains(f + "\": 1") or text.contains(f + "\":1")) else []
				return got, func(got): _sets.merge(got, true)):
			for s in ids:
				_sets[s] = null
		return
	if not Reading.may():
		return
	for s in _sets:
		for d in (_sets[s] if _sets[s] is Array else []):
			if r.markers.has(d[0]) and (int(d[1]) > 0 or _talk_behind(r, d[0])):
				_look(view, d, r.markers[d[0]].position)


# Whether the phase waits for a talk with a person of the door's own set who stands right by the door.
static func _talk_behind(r, door: String) -> bool:
	var at: Vector3 = r.markers[door].position
	for cs in r.phases.get(r.current, {}).get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			var mm: Dictionary = cb.get("tScriptMessageMap", {})
			if int(mm.get("eEventType", -1)) != EVENT_TALKED or int(r.counts.get(int(cb.dwUID), 0)) >= int(cb.get("nNeeded", 1)):
				continue
			for f in mm.get("arEventFilters", []):
				for pf in f.get("pMessageFilter", []):
					var h = pf.get("tMarkerHandle") if pf is Dictionary else null
					var k := "%d:%d" % [_sno(h.get("snoMarkerSet")), int(h.get("nID", -1))] if h is Dictionary else ""
					if k.get_slice(":", 0) == door.get_slice(":", 0) and r.markers.has(k) \
							and (r.markers[k].position as Vector3).distance_to(at) <= Rules.num("world.quest_door_person", 5.0):
						return true
	return false


func _look(view, d: Array, at: Vector3) -> void:
	for a in view.ambient.actors:
		if not a.get("door", false) or a.get("opened", false) or a.get("stands_open", false) or not is_instance_valid(a.get("node")) or (a.node as Node3D).position.distance_to(at) > 1.0:
			continue
		var open := int(d[1]) <= 0 or bool(Game.storage.condition_holds(int(d[1])))
		if a.get("kept", false) != (not open):
			print("quest doors: %s at %s is %s (condition %d)" % [d[0], at.snapped(Vector3.ONE * 0.1), "free" if open else "kept shut", int(d[1])])
		a["kept"] = not open
		if open and view.hero != null and (view.hero as Node3D).position.distance_to(at) < Rules.num("world.quest_door_reach", 40.0):
			view.ambient.open_door_at(at)
		return


const Rules = preload("res://viewer/rules.gd")
