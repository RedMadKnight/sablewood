extends Node
# Doors kept for a quest (docs/11 QD4k): a door's marker with fQuestRestricted 1 and a condition of its own
# (ptGizmoConditionData.snoGizmoCondition): the gate of Elias' chamber, 947750:961, whose condition holds in no phase of
# 574680 before 313, once the noble has told the hero to go in. While the condition does not hold nobody opens it.
# HYPOTHESIS, OURS: as it begins to hold the door opens by itself (the game's server does it; no record says who).

const Reading = preload("res://viewer/reading.gd")

var play = null           # the prologue
var _sets := {}           # marker set -> [[marker key, condition]] of its doors, null while it is read
var _wait := 0.0
var _held := {}           # marker key -> the condition held when last looked


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


static func _first(v) -> Dictionary:
	return v[0] if v is Array and not v.is_empty() and v[0] is Dictionary else {}


## [[marker key, condition]] of the doors a set keeps for a quest.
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
	return out


func _process(dt: float) -> void:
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
					got[s] = doors_of(JSON.parse_string(text), s) if text.contains("fQuestRestricted\": 1") or text.contains("fQuestRestricted\":1") else []
				return got, func(got): _sets.merge(got, true)):
			for s in ids:
				_sets[s] = null
		return
	if not Reading.may():
		return
	for s in _sets:
		for d in (_sets[s] if _sets[s] is Array else []):
			if r.markers.has(d[0]):
				_look(view, d, r.markers[d[0]].position)


func _look(view, d: Array, at: Vector3) -> void:
	for a in view.ambient.actors:
		if not a.get("door", false) or a.get("opened", false) or not is_instance_valid(a.get("node")) or (a.node as Node3D).position.distance_to(at) > 1.0:
			continue
		var open := bool(Game.storage.condition_holds(int(d[1])))
		if a.get("kept", false) != (not open):
			print("quest doors: %s at %s is %s (condition %d)" % [d[0], at.snapped(Vector3.ONE * 0.1), "free" if open else "kept shut", int(d[1])])
		a["kept"] = not open
		if open and view.hero != null and (view.hero as Node3D).position.distance_to(at) < Rules.num("world.quest_door_reach", 40.0):
			view.ambient.open_door_at(at)
		return


const Rules = preload("res://viewer/rules.gd")
