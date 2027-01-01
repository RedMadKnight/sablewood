extends RefCounted
# Which of a conversation's lines are said, and whose words they are (docs/11_conversations.md CV4). From the records of
# group 12, all 8,443 read:
#   ConversationCannedNode (377, nearly all the one child of a line set): the words and the voice are another conversation's,
#       snoCannedConversation; dwCannedNodeID is a line set there (323), a line (29) or a switch by speaker (24), whose case of the
#       same speaker is taken. Who speaks, whom he turns to and the pause stay the set's own.
#   snoCondition (94 line sets, one random selection): said only while it holds; unk_d8bf9e4 1: while it does not. HYPOTHESIS, by the pairs:
#       in Tirmair one line is "pre-flip, Nafain alive" with the flag, one "post-flip, Nafain dead" without, both ask for the same quest.
#       (The flag without a condition, 13 sets, says nothing.)
#   ConversationRandomSelectionNode.dwWeight: 100 in 6,240, 0 in 14, which are never drawn.
#   ConversationLineNode.fIsSFX (75): no words: snoSoundOverride is the sound itself (a knock, a growl), flSoundEffectDuration its time, s.
#   tRequirementsToBeActive.arSeasons (31 conversations): NOT USED, none of them is in any person's list of talks.
# OURS: of what a condition asks for and is not known here, nothing holds: no mercenary is hired, no variable set, one not set is worth 0.
#   Where nothing of a random choice may be said, any of it is. A canned random choice is drawn once, as the talk is read.

const Conditions = preload("res://viewer/quest_conditions.gd")
const SET := "ConversationLineSetNode"
const LINE := "ConversationLineNode"
const CANNED := "ConversationCannedNode"
const SWITCH := "ConversationSpeakerSwitchNode"
const CHOICE := "ConversationRandomChoiceNode"


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


static func _kids(n: Dictionary) -> Array:
	return (n.arChildNodes as Array).filter(func(k): return k is Dictionary) if n.get("arChildNodes") is Array else []


## For the worker: the conversation with its canned lines put in and its conditions read: [record, texts]. What is given is not changed.
static func ready(st, c, texts: Dictionary) -> Array:
	if not (c is Dictionary) or not (c.get("arRootNodes") is Array):
		return [c, texts]
	_know(st, c.arRootNodes)
	if not _has_canned(c.arRootNodes):
		return [c, texts]
	var words := texts.duplicate()
	var others := {}
	var out: Dictionary = c.duplicate()
	out.arRootNodes = (c.arRootNodes as Array).map(func(n): return _put_in(st, n, words, others, -1) if n is Dictionary else n)
	return [out, words]


static func _know(st, nodes: Array) -> void:
	for n in nodes:
		if n is Dictionary:
			if _sno(n.get("snoCondition")) > 0:
				Conditions.know(st, _sno(n.snoCondition))
			_know(st, _kids(n))


static func _has_canned(nodes: Array) -> bool:
	return nodes.any(func(n): return n is Dictionary and (String(n.get("__type", "")) == CANNED or _has_canned(_kids(n))))


static func _put_in(st, n: Dictionary, words: Dictionary, others: Dictionary, speaker: int) -> Dictionary:
	if _sno(n.get("snoSpeaker")) > 0:
		speaker = _sno(n.snoSpeaker)
	var canned = n if String(n.get("__type", "")) == CANNED else null
	for k in _kids(n):
		if canned == null and String(k.get("__type", "")) == CANNED and String(n.get("__type", "")) == SET:
			canned = k
	if canned == null:
		if not _has_canned(_kids(n)):
			return n
		var with := n.duplicate()
		with.arChildNodes = _kids(n).map(func(k): return _put_in(st, k, words, others, speaker))
		return with
	var conv := _sno(canned.get("snoCannedConversation"))
	if conv <= 0:
		return n
	if not others.has(conv):
		others[conv] = [JSON.parse_string(st.record_json(conv)), st.texts(conv)]
	var c = others[conv][0]
	var said := _set_of(c.get("arRootNodes", []) if c is Dictionary else [], int(canned.get("dwCannedNodeID", -1)), speaker)
	if said.is_empty():
		print("quest: the canned line %d of conversation %d is not there" % [int(canned.get("dwCannedNodeID", -1)), conv])
		return n
	var out := n.duplicate()
	if String(n.get("__type", "")) == CANNED:      # a root of its own: the whole set is the other's
		out = said.duplicate()
		out.dwNodeID = n.get("dwNodeID", -1)
		out.dwNextNodeID = n.get("dwNextNodeID", -1)
	out.arChildNodes = said.get("arChildNodes", [])
	out["_from"] = {"conv": conv, "node": int(said.get("dwNodeID", -1))}
	var theirs := "Line%d." % int(said.get("dwNodeID", -1))
	var mine := "Line%d." % int(out.get("dwNodeID", -1))
	for k in others[conv][1]:
		if String(k).begins_with(theirs):
			words[mine + String(k).substr(theirs.length())] = others[conv][1][k]
	return out


# The line set of this number, or the one the line of this number is in; of a switch or a choice one that `speaker` may say.
static func _set_of(nodes: Array, id: int, speaker: int, inside := {}) -> Dictionary:
	for n in nodes:
		if not (n is Dictionary):
			continue
		if int(n.get("dwNodeID", -1)) == id:
			return inside if String(n.get("__type", "")) == LINE else _drawn(n, speaker)
		var s := _set_of(_kids(n), id, speaker, n if String(n.get("__type", "")) == SET else inside)
		if not s.is_empty():
			return s
	return {}


static func _drawn(n: Dictionary, speaker: int) -> Dictionary:
	if String(n.get("__type", "")) == SET:
		return n
	var of := _kids(n)
	if String(n.get("__type", "")) == SWITCH:
		of = of.filter(func(k): return _sno(k.get("snoSpeaker")) == speaker)
	elif String(n.get("__type", "")) == CHOICE:
		of = [draw(n)]
	for k in of:
		var s := _drawn(k, speaker)
		if not s.is_empty():
			return s
	return {}


## Whether the node is said now. `facts`: as quest_conditions.gd holds() takes them.
static func said_now(n: Dictionary, facts := {}) -> bool:
	var c := _sno(n.get("snoCondition"))
	if c > 0 and Conditions._trees.has(c):
		facts = facts.duplicate()
		facts["unset"] = true
		if (Conditions.holds(c, facts) == true) == (int(n.get("unk_d8bf9e4", 0)) != 0):
			return false
	# a selection all of whose sets are not said says nothing
	return String(n.get("__type", "")) != "ConversationRandomSelectionNode" or _kids(n).is_empty() or _kids(n).any(func(k): return said_now(k, facts))


## One of a random choice's children, by their weights.
static func draw(n: Dictionary, facts := {}) -> Dictionary:
	var of := _kids(n)
	var may := of.filter(func(k): return float(k.get("dwWeight", 100)) > 0.0 and said_now(k, facts))
	if may.is_empty():
		may = of.filter(func(k): return float(k.get("dwWeight", 100)) > 0.0)
	if may.is_empty():
		return {}
	var all := 0.0
	for k in may:
		all += float(k.get("dwWeight", 100))
	var at := randf() * all
	for k in may:
		at -= float(k.get("dwWeight", 100))
		if at < 0.0:
			return k
	return may[-1]


## The sound a line is in place of words: {"sound" (-1: none), "long"}; {} where it has words.
static func effect(n: Dictionary) -> Dictionary:
	for ln in [n] + _kids(n):
		if int(ln.get("fIsSFX", 0)) != 0:
			return {"sound": _sno(ln.get("snoSoundOverride")), "long": float(ln.get("flSoundEffectDuration", 0.0))}
	return {}
