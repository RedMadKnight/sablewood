# Who turns to whom and who looks at whom in a talk, by its effect group (docs/14_effects.md E7). The three most frequent kinds of
# events nothing here played: ObjectLookAt 18,633, ObjectTurnToFace 16,849, ObjectTurnToOriginalFacing 7,653, nearly all in groups "Conv_...".
# From the game:
#   TriggerEventAddObject: dwID the number the others go by; eAddType 1 the hero, 3 the actor named (as talk_staging.gd has it);
#   TriggerEventObjectTurnToFace: dwObjectID turns to dwTargetID; aThreshold (25 degrees in all but 14);
#   TriggerEventObjectTurnToOriginalFacing: dwObjectID turns back; TriggerEventObjectLookAt: dwObjectID, dwTargetID, tDuration;
#   TriggerEventPlayConversationLine: dwConversationNodeID, the line set; 16,648 of 16,838 turns lie within half a second of a line's start.
# HYPOTHESIS: within aThreshold one does not turn; unk_f1b6afc is the turn's speed, radians a second (pi in 15,106, 4 pi in 1,731); a look
#   of tDuration 0 (12,802) lasts until the next.
# NOT READ: unk_d74c75c (120 degrees in nearly all), unk_23237e1, fUseLookAtThreshold: not known. The looks are read, but no head turns
#   by them yet: which bones, and how far, the talk's group does not say.
extends RefCounted

const LEAD := 0.5                        # s before a line's start that still belong to it (see above)
const HERO := 0


## {line set: [{at (s from the line's start, may be below 0), what: "turn", "look" or "back", who, to, from (radians), speed, long}]};
## who and to: an actor, or HERO.
static func read(group) -> Dictionary:
	var events := []
	var who := {}
	for item in (group.get("ptEffects") if group is Dictionary and group.get("ptEffects") is Array else []):
		var told = item.get("tMsgTriggeredEvents") if item is Dictionary else null
		for ev in (told.get("ptTriggerEvent") if told is Dictionary and told.get("ptTriggerEvent") is Array else []):
			if not (ev is Dictionary) or int((ev.get("tConditions", {}) as Dictionary).get("bMute", 0)) != 0:
				continue
			events.append(ev)
			if String(ev.get("__type", "")) == "TriggerEventAddObject":
				var what = ev.get("snoname")
				if int(ev.get("eAddType", 0)) == 1:
					who[int(ev.get("dwID", -1))] = HERO
				elif int(ev.get("eAddType", 0)) == 3 and what is Dictionary and int(what.get("sno", 0)) > 0:
					who[int(ev.get("dwID", -1))] = int(what.sno)
	var lines := []
	for ev in events:
		if String(ev.get("__type", "")) == "TriggerEventPlayConversationLine":
			lines.append([_at(ev), int(ev.get("dwConversationNodeID", -1))])
	lines.sort_custom(func(a, b): return a[0] < b[0])
	var out := {}
	if lines.is_empty():
		return out
	for ev in events:
		var what: String = {"TriggerEventObjectTurnToFace": "turn", "TriggerEventObjectLookAt": "look", "TriggerEventObjectTurnToOriginalFacing": "back"}.get(String(ev.get("__type", "")), "")
		var one = who.get(int(ev.get("dwObjectID", -1)))
		var to = who.get(int(ev.get("dwTargetID", -1)))
		if what == "" or one == null or (what != "back" and (to == null or to == one)):
			continue
		var line: Array = lines[0]
		for l in lines:
			if l[0] <= _at(ev) + LEAD:
				line = l
		if not out.has(line[1]):
			out[line[1]] = []
		out[line[1]].append({"at": _at(ev) - line[0], "what": what, "who": one, "to": to if to != null else one, "from": float(ev.get("aThreshold", 0.0)),
			"speed": float(ev.get("unk_f1b6afc", PI)), "long": float(ev.get("tDuration", 0.0))})
	for k in out:
		(out[k] as Array).sort_custom(func(a, b): return a.at < b.at)
	return out


## Those of a conversation's group (the worker): `staging` is talk_staging.gd, which knows the groups by their names.
static func of(st, conv: int, staging) -> Dictionary:
	var id := int(staging._named.get("Conv_" + String(st.sno_info(conv).get("name", "?")), -1))
	return read(JSON.parse_string(st.record_json(id))) if id > 0 else {}


static func _at(ev: Dictionary) -> float:
	return float((ev.get("tConditions", {}) as Dictionary).get("tDelay", 0.0))


## How far `who` has to turn (radians about the scene's up) for event `e` to face `to`; 0 where it stands as it is. `home`: the basis
## it had before the talk.
static func by_how_much(who: Transform3D, e: Dictionary, to: Vector3, home: Basis) -> float:
	if e.what == "look":
		return 0.0
	var way := home.x if e.what == "back" else to - who.origin
	if Vector2(way.x, way.y).length() < 0.05:
		return 0.0
	var by := angle_difference(atan2(who.basis.x.y, who.basis.x.x), atan2(way.y, way.x))
	return by if absf(by) > maxf(0.02, float(e.from)) else 0.0


## Turns `node`; the seconds it takes. Its own +x is its front, z the scene's up.
static func turn(node: Node3D, e: Dictionary, to: Vector3, home: Basis) -> float:
	var by := by_how_much(node.transform, e, to, home)
	if by == 0.0 or not node.is_inside_tree():
		return 0.0
	var long := absf(by) / clampf(float(e.speed), 0.5, 1000.0)
	var from := node.transform.basis
	node.create_tween().tween_method(func(t: float): node.transform.basis = Basis(Vector3(0, 0, 1), by * t) * from, 0.0, 1.0, long)
	return long
