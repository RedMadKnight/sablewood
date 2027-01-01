extends RefCounted
# How a conversation is staged, from its effect group "Conv_<its name>" (docs/11_conversations.md CV10): who takes part,
# what the hero does, whom the camera goes to and when, the pause between two lines. Reading only: quest_runner.gd plays it.
#
# Its times are of the English voices (a PlayConversationLine lasts as long as the line's enUS display time), so whatever
# happens is kept by the line it is nearest to, from that line's start. dwConversationNodeID is a line set. One in five
# names a set the conversation has no more: the group is older than its record then, and that line is said without it.

const PLAYER := 47844            # the speaker "Player"
const GROUPS := 14
const TARGET_NONE := 2
const LONGEST_PAUSE := 3.0       # ours, s: two lines farther apart in the group do not follow each other
const LONGEST_LEAD := 1.0        # ours, s: a group whose first line comes later than this is no plain talk's
const Observers = preload("res://viewer/observers.gd")
static var _named := {}          # "Conv_<name>" -> effect group


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


## Worker: the staging of a conversation, {} when it has none. `c`: its record.
static func of(st, conv: int, c) -> Dictionary:
	if _named.is_empty():
		for x in st.toc_entries(GROUPS):
			if String(x.name).begins_with("Conv_"):
				_named[String(x.name)] = int(x.id)
	var id := int(_named.get("Conv_" + String(st.sno_info(conv).get("name", "?")), -1))
	if id <= 0:
		return {}
	var s := read(JSON.parse_string(st.record_json(id)), c)
	for n in s.get("lines", {}):
		for shot in s.lines[n].shots:
			if not s.lengths.has(shot.observer):
				var o = JSON.parse_string(st.record_json(int(shot.observer)))
				s.lengths[shot.observer] = length_of(o)
				s.observers[shot.observer] = Observers.of(o, int(shot.observer))
	return s


## How far from what it looks at an observer's camera stands (ObserverDefinition), 0: not known.
static func length_of(o) -> float:
	if not (o is Dictionary and o.get("wvCameraOffsetVector") is Array and (o.wvCameraOffsetVector as Array).size() == 3):
		return 0.0
	var v: Array = o.wvCameraOffsetVector
	return Vector3(v[0], v[1], v[2]).length() * float(o.get("flCameraOffsetScalar", 1.0))


## {"lines": {set: {at, long, by, shots: [{off, to, long, observer, within, easing}], clips: [{off, by, long, ref}]}}, "back": s,
## "back_easing", "lengths": {observer: m}, "observers": {observer: what observers.gd knows of it}, "states": {audio state's group: value}}. `by` and `to`: an actor, or PLAYER for the hero.
##
## The camera's events, counted over 500 groups (1,526): observer_conversation_simple in 1,050, none (the play's) in 473. eTargetType 1: an
## actor of the group, 2: none is named. HYPOTHESIS: the hero (83 talks begin so, and all ways back have it). flRadiusConstraint is 3 in the 603
## shots that go from one speaker to another within a talk, 0 in the first and in the way back. HYPOTHESIS: metres; the camera goes only so far
## that it looks at no more than this from its target, so between two who stand close it stays (hero.gd look_to).
static func read(group, c) -> Dictionary:
	var out := {"lines": {}, "back": 0.0, "back_easing": Observers.SMOOTH, "lengths": {}, "observers": {}, "states": {}}
	if not (group is Dictionary):
		return {}
	var speakers := {}      # line set -> its speaker
	_sets(c.get("arRootNodes") if c is Dictionary else null, speakers)
	var events := []
	var who := {}
	for item in (group.get("ptEffects") if group.get("ptEffects") is Array else []):
		var told = item.get("tMsgTriggeredEvents") if item is Dictionary else null
		for ev in (told.get("ptTriggerEvent", []) if told is Dictionary and told.get("ptTriggerEvent") is Array else []):
			if not (ev is Dictionary) or int((ev.get("tConditions", {}) as Dictionary).get("bMute", 0)) != 0:
				continue
			events.append(ev)
			if String(ev.get("__type", "")) == "TriggerEventAddObject":
				if int(ev.get("eAddType", 0)) == 1:
					who[int(ev.get("dwID", -1))] = PLAYER
				elif int(ev.get("eAddType", 0)) == 3 and _sno(ev.get("snoname")) > 0:
					who[int(ev.get("dwID", -1))] = _sno(ev.snoname)
	for ev in events:
		if String(ev.get("__type", "")) != "TriggerEventPlayConversationLine":
			continue
		var n := int(ev.get("dwConversationNodeID", -1))
		var by := int(who.get(int(ev.get("dwActorID", -1)), -1))
		# a set of the same number said by the hero in the one and by another in the other is not the same line
		if not speakers.has(n) or by <= 0 or (by == PLAYER) != (int(speakers[n]) == PLAYER) or out.lines.has(n):
			continue
		out.lines[n] = {"at": _at(ev), "long": float(ev.get("tDuration", 0.0)), "by": by, "shots": [], "clips": []}
	if out.lines.is_empty():
		return {}
	for ev in events:
		match String(ev.get("__type", "")):
			"TriggerEventCameraTransitionToObserver":
				var to := PLAYER if int(ev.get("eTargetType", 1)) == TARGET_NONE else int(who.get(int(ev.get("dwTargetID", -1)), -1))
				var observer := _sno(ev.get("snoObserver"))
				if observer <= 0:
					if float(ev.get("tDuration", 0.0)) > out.back:      # the play camera again
						out.back = float(ev.get("tDuration", 0.0))
						out.back_easing = int(ev.get("eBlendEasing", 0))
				elif to > 0:
					var line := _nearest(out.lines, _at(ev), to)
					if line.is_empty() and int(ev.get("eTargetType", 1)) == TARGET_NONE:
						line = _nearest(out.lines, _at(ev), -1)
					if not line.is_empty():
						line.shots.append({"off": _at(ev) - line.at, "to": to, "long": float(ev.get("tDuration", 0.0)), "observer": observer, "within": float(ev.get("flRadiusConstraint", 0.0)),
							"easing": int(ev.get("eBlendEasing", 0))})
			"TriggerEventSetAudioState":
				var s = ev.get("tAudioState")
				if s is Dictionary and s.get("tGroup") is Dictionary and s.get("tValue") is Dictionary:
					out.states[int(s.tGroup.get("uID", 0))] = int(s.tValue.get("uID", 0))
			"TriggerEventActorPlayAnimation":
				var by := int(who.get(int(ev.get("dwActorID", -1)), -1))
				var ref = ev.get("snonameAnim")
				if by > 0 and ref is Dictionary and String(ref.get("name", "")) != "":
					var line := _nearest(out.lines, _at(ev), by)
					if not line.is_empty():
						line.clips.append({"off": _at(ev) - line.at, "by": by, "long": float(ev.get("tDuration", 0.0)), "ref": ref})
	return out


static func _sets(nodes, into: Dictionary) -> void:
	for n in (nodes if nodes is Array else []):
		if n is Dictionary:
			if String(n.get("__type", "")) == "ConversationLineSetNode":
				into[int(n.get("dwNodeID", -1))] = _sno(n.get("snoSpeaker"))
			else:
				_sets(n.get("arChildNodes"), into)


static func _at(ev: Dictionary) -> float:
	return float((ev.get("tConditions", {}) as Dictionary).get("tDelay", 0.0))


# The line of `by` (-1: anybody's) that starts nearest to `at`; none within LONGEST_PAUSE: {}.
static func _nearest(lines: Dictionary, at: float, by: int) -> Dictionary:
	var best := {}
	for n in lines:
		var l: Dictionary = lines[n]
		if (by < 0 or int(l.by) == by) and absf(l.at - at) <= (LONGEST_PAUSE if best.is_empty() else absf(best.at - at)):
			best = l
	return best


## The pause between two line sets, s; -1: the group does not have them one after the other.
static func pause(staging: Dictionary, from: int, to: int) -> float:
	var lines: Dictionary = staging.get("lines", {})
	if not lines.has(from) or not lines.has(to):
		return -1.0
	var p: float = lines[to].at - lines[from].at - lines[from].long
	return p if p >= 0.0 and p <= LONGEST_PAUSE else -1.0


## The time before the first line, in which the camera sets out.
static func lead(staging: Dictionary, first: int) -> float:
	var at := float((staging.get("lines", {}).get(first, {}) as Dictionary).get("at", 0.0))
	return at if at <= LONGEST_LEAD else 0.0


## Speaker -> the actor who says their lines, where the group names one.
static func stand_ins(staging: Dictionary, c) -> Dictionary:
	var speakers := {}
	_sets(c.get("arRootNodes") if c is Dictionary else null, speakers)
	var out := {}
	for n in staging.get("lines", {}):
		if int(staging.lines[n].by) != PLAYER and speakers.has(n):
			out[int(speakers[n])] = int(staging.lines[n].by)
	return out
